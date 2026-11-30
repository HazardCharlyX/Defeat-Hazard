//! Who writes a place of the title's memory: `DEFEAT_DATA_BREAK=<rva>[,<rva>...]` (hexadecimal,
//! offsets in the title's image, at most four, each 4-byte aligned) sets the processor's data
//! breakpoints on writes to those four bytes in every thread of the process, and logs each write
//! (at most [`MOST`]): the value now there and the stack of the code that wrote it, as
//! `module+rva`. Threads made later get them within a tenth of a second.
//!
//! For a flag the title waits on that something never sets (HDR presented in two planes: its
//! start waits on `+0x78acb20`, which in SDR gets a time ~20 s in): the stack of the write in a
//! run that works says what to look for in one that does not.

use std::sync::atomic::{AtomicU32, AtomicUsize, Ordering::Relaxed};

use windows_sys::Win32::Foundation::{CloseHandle, EXCEPTION_SINGLE_STEP};
use windows_sys::Win32::System::Diagnostics::Debug::{
    AddVectoredExceptionHandler, CONTEXT, CONTEXT_DEBUG_REGISTERS_AMD64, EXCEPTION_POINTERS,
    GetThreadContext, SetThreadContext,
};
use windows_sys::Win32::System::Threading::{
    GetCurrentThreadStackLimits, OpenThread, ResumeThread, SuspendThread, THREAD_GET_CONTEXT,
    THREAD_SET_CONTEXT, THREAD_SUSPEND_RESUME,
};

use crate::crash::{MAX_FRAMES, locate, unwind_into};

/// The most writes logged.
const MOST: u32 = 40;

/// The watched addresses (0: unused slot).
static PLACES: [AtomicUsize; 4] = [const { AtomicUsize::new(0) }; 4];
static LOGGED: AtomicU32 = AtomicU32::new(0);

#[repr(C, align(16))]
struct Aligned(CONTEXT);

/// `DR7`: local enable, break on writes, 4 bytes, for each slot in use.
fn dr7(used: usize) -> u64 {
    (0..used).fold(0u64, |v, i| v | 1 << (2 * i) | 0b01 << (16 + 4 * i) | 0b11 << (18 + 4 * i))
}

/// Reads `DEFEAT_DATA_BREAK` and, if set, watches those places of the image at `base` (`size`
/// bytes) from now on.
pub fn data_break(base: usize, size: usize) {
    let Ok(list) = std::env::var("DEFEAT_DATA_BREAK") else {
        return;
    };
    let places: Vec<usize> = list
        .split(',')
        .filter_map(|r| usize::from_str_radix(r.trim().trim_start_matches("0x"), 16).ok())
        .filter(|&rva| rva % 4 == 0 && rva + 4 <= size)
        .take(4)
        .map(|rva| base + rva)
        .collect();
    if places.is_empty() {
        return;
    }
    for (slot, &at) in PLACES.iter().zip(&places) {
        slot.store(at, Relaxed);
    }
    eprintln!("Defeat-Hazard: data breakpoints on writes at {}", places.iter().map(|&a| locate(a)).collect::<Vec<_>>().join(", "));
    // SAFETY: registers a handler that only answers the breakpoints set here.
    unsafe { AddVectoredExceptionHandler(1, Some(on_break)) };
    let (used, control) = (places.len(), dr7(places.len()));
    std::thread::spawn(move || {
        let mut armed = std::collections::HashSet::new();
        loop {
            for id in crate::stacks::other_threads() {
                if armed.insert(id) {
                    arm(id, used, control);
                }
            }
            std::thread::sleep(std::time::Duration::from_millis(100));
        }
    });
}

/// Sets the debug registers of thread `id` (suspended meanwhile).
fn arm(id: u32, used: usize, control: u64) {
    // SAFETY: a thread of this process, opened, suspended, its debug registers set, resumed.
    unsafe {
        let thread = OpenThread(THREAD_SUSPEND_RESUME | THREAD_GET_CONTEXT | THREAD_SET_CONTEXT, 0, id);
        if thread.is_null() {
            return;
        }
        if SuspendThread(thread) != u32::MAX {
            let mut context = Aligned(std::mem::zeroed());
            context.0.ContextFlags = CONTEXT_DEBUG_REGISTERS_AMD64;
            if GetThreadContext(thread, &mut context.0) != 0 {
                let at = |i: usize| if i < used { PLACES[i].load(Relaxed) as u64 } else { 0 };
                context.0.Dr0 = at(0);
                context.0.Dr1 = at(1);
                context.0.Dr2 = at(2);
                context.0.Dr3 = at(3);
                context.0.Dr7 = control;
                SetThreadContext(thread, &context.0);
            }
            ResumeThread(thread);
        }
        CloseHandle(thread);
    }
}

unsafe extern "system" fn on_break(info: *mut EXCEPTION_POINTERS) -> i32 {
    const CONTINUE_EXECUTION: i32 = -1;
    const CONTINUE_SEARCH: i32 = 0;
    // SAFETY: the system passes the exception being dispatched and its context.
    let (record, context) = unsafe { (&*(*info).ExceptionRecord, &mut *(*info).ContextRecord) };
    let hit = context.Dr6 & 0xf;
    if record.ExceptionCode != EXCEPTION_SINGLE_STEP || hit == 0 {
        return CONTINUE_SEARCH;
    }
    context.Dr6 = 0;
    if LOGGED.fetch_add(1, Relaxed) < MOST {
        let slot = hit.trailing_zeros() as usize;
        let at = PLACES[slot].load(Relaxed);
        // SAFETY: a watched place, inside the mapped image.
        let value = unsafe { (at as *const u32).read_volatile() };
        let (mut low, mut high) = (0, 0);
        // SAFETY: writes this thread's stack bounds.
        unsafe { GetCurrentThreadStackLimits(&mut low, &mut high) };
        let mut frames = Vec::with_capacity(MAX_FRAMES);
        unwind_into(*context, low, high, &mut frames);
        eprintln!("Defeat-Hazard: data breakpoint: {} written, now {value:#x}; stack (the first is just after the write):", locate(at));
        for (i, pc) in frames.into_iter().take(16).enumerate() {
            eprintln!("    #{i:<2} {}", locate(pc as usize));
        }
    }
    CONTINUE_EXECUTION
}

#[cfg(test)]
mod tests {
    use super::*;
    use windows_sys::Win32::System::Threading::GetCurrentThreadId;

    static TARGET: AtomicU32 = AtomicU32::new(0);

    #[test]
    fn a_write_from_another_thread_is_caught() {
        PLACES[0].store(TARGET.as_ptr() as usize, Relaxed);
        // SAFETY: as in `data_break`.
        unsafe { AddVectoredExceptionHandler(1, Some(on_break)) };
        let (tx, rx) = std::sync::mpsc::channel();
        let (go_tx, go_rx) = std::sync::mpsc::channel::<()>();
        let worker = std::thread::spawn(move || {
            // SAFETY: a plain query.
            tx.send(unsafe { GetCurrentThreadId() }).unwrap();
            go_rx.recv().unwrap();
            TARGET.store(0x1234, Relaxed);
        });
        let id = rx.recv().unwrap();
        let before = LOGGED.load(Relaxed);
        arm(id, 1, dr7(1));
        go_tx.send(()).unwrap();
        worker.join().unwrap();
        assert_eq!(TARGET.load(Relaxed), 0x1234);
        assert_eq!(LOGGED.load(Relaxed), before + 1, "the write was caught once");
    }
}
