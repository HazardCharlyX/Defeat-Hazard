//! Who writes a place of the title's memory: `DEFEAT_DATA_BREAK=<rva>[,<rva>...]` (hexadecimal,
//! offsets in the title's image, at most four, each 4-byte aligned) sets the processor's data
//! breakpoints on writes to those four bytes in every thread of the process, and logs each write
//! (at most [`MOST`]): the value now there and the stack of the code that wrote it, as
//! `module+rva`. Threads made later get them within a tenth of a second.
//!
//! For a flag the title waits on that something never sets (HDR presented in two planes: its
//! start waits on `+0x78acb20`, which in SDR gets a time ~20 s in): the stack of the write in a
//! run that works says what to look for in one that does not.

//! `DEFEAT_CODE_BREAK=<rva>[,<rva>...]`: the same registers as breakpoints on executing those
//! places (a function's first byte, say): how many times each ran, counted, with the stack of the
//! first few. Both lists share the processor's four slots, writes first.

use std::sync::atomic::{AtomicU8, AtomicU32, AtomicU64, AtomicUsize, Ordering::Relaxed};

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
/// Stacks logged for each code breakpoint.
const STACKS_EACH: u64 = 3;

/// The watched addresses (0: unused slot).
static PLACES: [AtomicUsize; 4] = [const { AtomicUsize::new(0) }; 4];
/// Each slot's kind: [`WRITE`] or [`EXECUTE`].
static KINDS: [AtomicU8; 4] = [const { AtomicU8::new(WRITE) }; 4];
static HITS: [AtomicU64; 4] = [const { AtomicU64::new(0) }; 4];
static LOGGED: AtomicU32 = AtomicU32::new(0);
const WRITE: u8 = 1;
const EXECUTE: u8 = 0;

#[repr(C, align(16))]
struct Aligned(CONTEXT);

/// `DR7`: local enable for each slot in use; writes of 4 bytes, or execution.
fn dr7(kinds: &[u8]) -> u64 {
    kinds.iter().enumerate().fold(0u64, |v, (i, &k)| {
        let rw_len: u64 = if k == WRITE { 0b1101 } else { 0 };
        v | 1 << (2 * i) | rw_len << (16 + 4 * i)
    })
}

fn rvas(name: &str, size: usize, align: usize) -> Vec<usize> {
    std::env::var(name)
        .unwrap_or_default()
        .split(',')
        .filter_map(|r| usize::from_str_radix(r.trim().trim_start_matches("0x"), 16).ok())
        .filter(|&rva| rva % align == 0 && rva + 4 <= size)
        .collect()
}

/// Reads `DEFEAT_DATA_BREAK` and `DEFEAT_CODE_BREAK` and, if set, watches those places of the
/// image at `base` (`size` bytes) from now on.
pub fn data_break(base: usize, size: usize) {
    let mut slots: Vec<(usize, u8)> = rvas("DEFEAT_DATA_BREAK", size, 4).into_iter().map(|r| (base + r, WRITE)).collect();
    slots.extend(rvas("DEFEAT_CODE_BREAK", size, 1).into_iter().map(|r| (base + r, EXECUTE)));
    slots.truncate(4);
    if slots.is_empty() {
        return;
    }
    for (i, &(at, kind)) in slots.iter().enumerate() {
        PLACES[i].store(at, Relaxed);
        KINDS[i].store(kind, Relaxed);
    }
    let said = |k: u8| slots.iter().filter(|s| s.1 == k).map(|s| locate(s.0)).collect::<Vec<_>>().join(", ");
    eprintln!("Defeat-Hazard: breakpoints on writes at [{}], on running [{}]", said(WRITE), said(EXECUTE));
    // SAFETY: registers a handler that only answers the breakpoints set here.
    unsafe { AddVectoredExceptionHandler(1, Some(on_break)) };
    let kinds: Vec<u8> = slots.iter().map(|s| s.1).collect();
    let (used, control) = (slots.len(), dr7(&kinds));
    std::thread::spawn(move || {
        let mut armed = std::collections::HashSet::new();
        let mut said_at = std::time::Instant::now();
        let mut last = [0u64; 4];
        loop {
            for id in crate::stacks::other_threads() {
                if armed.insert(id) {
                    arm(id, used, control);
                }
            }
            if said_at.elapsed() >= std::time::Duration::from_secs(5) {
                said_at = std::time::Instant::now();
                let now: [u64; 4] = std::array::from_fn(|i| HITS[i].load(Relaxed));
                if now != last {
                    last = now;
                    let line: Vec<String> = (0..used).map(|i| format!("{} {}", locate(PLACES[i].load(Relaxed)), now[i])).collect();
                    eprintln!("Defeat-Hazard: breakpoint hits so far: {}", line.join(", "));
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
    let slot = hit.trailing_zeros() as usize;
    let at = PLACES[slot].load(Relaxed);
    let n = HITS[slot].fetch_add(1, Relaxed);
    let write = KINDS[slot].load(Relaxed) == WRITE;
    if !write {
        // Resume flag: the instruction runs once without breaking again.
        context.EFlags |= 1 << 16;
    }
    let log = if write { LOGGED.fetch_add(1, Relaxed) < MOST } else { n < STACKS_EACH };
    if log {
        let (mut low, mut high) = (0, 0);
        // SAFETY: writes this thread's stack bounds.
        unsafe { GetCurrentThreadStackLimits(&mut low, &mut high) };
        let mut frames = Vec::with_capacity(MAX_FRAMES);
        unwind_into(*context, low, high, &mut frames);
        if write {
            // SAFETY: a watched place, inside the mapped image.
            let value = unsafe { (at as *const u32).read_volatile() };
            eprintln!("Defeat-Hazard: data breakpoint: {} written, now {value:#x}; stack (the first is just after the write):", locate(at));
        } else {
            eprintln!("Defeat-Hazard: code breakpoint: {} run (time {}); stack:", locate(at), n + 1);
        }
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
        KINDS[0].store(WRITE, Relaxed);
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
        arm(id, 1, dr7(&[WRITE]));
        go_tx.send(()).unwrap();
        worker.join().unwrap();
        assert_eq!(TARGET.load(Relaxed), 0x1234);
        assert_eq!(LOGGED.load(Relaxed), before + 1, "the write was caught once");
    }

    #[inline(never)]
    extern "C" fn watched(x: u32) -> u32 {
        std::hint::black_box(x.wrapping_mul(3) ^ 0x55)
    }

    #[test]
    fn running_a_function_is_counted() {
        // Slot 1, so the write test's slot 0 is left alone if both run.
        let f = watched as usize;
        PLACES[1].store(f, Relaxed);
        KINDS[1].store(EXECUTE, Relaxed);
        // SAFETY: as in `data_break`.
        unsafe { AddVectoredExceptionHandler(1, Some(on_break)) };
        let (tx, rx) = std::sync::mpsc::channel();
        let (go_tx, go_rx) = std::sync::mpsc::channel::<()>();
        let worker = std::thread::spawn(move || {
            // SAFETY: a plain query.
            tx.send(unsafe { GetCurrentThreadId() }).unwrap();
            go_rx.recv().unwrap();
            (0..3).map(|i| watched(std::hint::black_box(i))).sum::<u32>()
        });
        let id = rx.recv().unwrap();
        let before = HITS[1].load(Relaxed);
        // Slot 0 unused here: only slot 1 enabled.
        PLACES[0].store(0, Relaxed);
        let control = dr7(&[WRITE, EXECUTE]) & !0b11 & !(0b1111 << 16);
        arm(id, 2, control);
        go_tx.send(()).unwrap();
        let sum = worker.join().unwrap();
        assert_eq!(sum, (0..3).map(|i: u32| i.wrapping_mul(3) ^ 0x55).sum::<u32>(), "the function still ran right");
        assert_eq!(HITS[1].load(Relaxed), before + 3, "each of its three runs was counted");
    }
}
