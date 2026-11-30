//! HDR output (`DEFEAT_HDR=1`, off by default).
//!
//! The title asks whether it may render HDR (`XDisplayTryEnableHdrMode`, public GDK docs). Until
//! now the answer was always "disabled", as the window presented SDR. With the switch on and the
//! PC's screen in HDR (Windows' "Use HDR"), it is "enabled", with the screen's luminances as
//! the tone-map range; the swap chain then shows what the title presents in the HDR colour
//! space that fits its format ([`space_for`]), and our own overlays (F1 menu, F3 panel, fps
//! line) are drawn at a paper white instead of the screen's peak ([`white_nits`]).

use std::sync::atomic::{AtomicBool, Ordering};

use windows::Win32::Graphics::Dxgi::Common::*;

/// `DEFEAT_HDR=1`: HDR may be offered to the title.
pub fn asked() -> bool {
    static ON: std::sync::OnceLock<bool> = std::sync::OnceLock::new();
    *ON.get_or_init(|| std::env::var_os("DEFEAT_HDR").is_some_and(|v| v == "1"))
}

/// The title was told HDR is enabled.
static TOLD: AtomicBool = AtomicBool::new(false);
/// The swap chain shows an HDR colour space.
static SHOWN: AtomicBool = AtomicBool::new(false);

pub(crate) fn told() -> bool {
    TOLD.load(Ordering::Relaxed)
}

pub(crate) fn shown() -> bool {
    SHOWN.load(Ordering::Relaxed)
}

pub(crate) fn set_shown(on: bool) {
    SHOWN.store(on, Ordering::Relaxed);
}

/// The luminances of the first screen Windows shows in HDR (ST 2084 / BT.2020), in nits:
/// least, peak, peak over the full frame. `None` if no screen is in HDR.
#[cfg(windows)]
fn display() -> Option<[f32; 3]> {
    use windows::Win32::Graphics::Dxgi::*;
    use windows::core::Interface;
    // SAFETY: plain DXGI queries.
    unsafe {
        let factory: IDXGIFactory1 = CreateDXGIFactory1().ok()?;
        let mut a = 0;
        while let Ok(adapter) = factory.EnumAdapters1(a) {
            a += 1;
            let mut o = 0;
            while let Ok(output) = adapter.EnumOutputs(o) {
                o += 1;
                let Ok(output) = output.cast::<IDXGIOutput6>() else { continue };
                let Ok(desc) = output.GetDesc1() else { continue };
                if desc.ColorSpace == DXGI_COLOR_SPACE_RGB_FULL_G2084_NONE_P2020 {
                    return Some([desc.MinLuminance, desc.MaxLuminance, desc.MaxFullFrameLuminance]);
                }
            }
        }
    }
    None
}

#[cfg(not(windows))]
fn display() -> Option<[f32; 3]> {
    None
}

/// The title asks for HDR: whether it is enabled, and if so the tone-map range to tell it
/// (least, peak, full-frame peak, nits). Off unless [`asked`] and a screen is in HDR.
pub fn offer() -> Option<[f32; 3]> {
    if !asked() {
        return None;
    }
    let Some([least, peak, full]) = display() else {
        tracing::warn!("HDR asked for (DEFEAT_HDR=1) but no screen is in HDR: turn on \"Use HDR\" in Windows' display settings");
        return None;
    };
    // A screen that reports nothing: a common HDR10 range.
    let peak = if peak > 0.0 { peak } else { 1000.0 };
    let full = if full > 0.0 { full.min(peak) } else { peak };
    TOLD.store(true, Ordering::Relaxed);
    Some([least.max(0.0), peak, full])
}

/// The colour space a swap chain of `format` shows what the title presents in, while the
/// title renders HDR: 10-bit as HDR10 (ST 2084, BT.2020), half floats as scRGB (linear,
/// BT.709, 1.0 = 80 nits). Else SDR.
pub(crate) fn space_for(format: DXGI_FORMAT) -> DXGI_COLOR_SPACE_TYPE {
    if !told() {
        return DXGI_COLOR_SPACE_RGB_FULL_G22_NONE_P709;
    }
    match format {
        DXGI_FORMAT_R10G10B10A2_UNORM => DXGI_COLOR_SPACE_RGB_FULL_G2084_NONE_P2020,
        DXGI_FORMAT_R16G16B16A16_FLOAT => DXGI_COLOR_SPACE_RGB_FULL_G10_NONE_P709,
        _ => DXGI_COLOR_SPACE_RGB_FULL_G22_NONE_P709,
    }
}

/// Our overlays' white in HDR: the reference white of BT.2408 (203 nits), not the peak.
#[cfg_attr(not(test), allow(dead_code))]
pub(crate) const fn white_nits() -> f32 {
    203.0
}

/// Overlay white in HDR10: ST 2084 of 203 nits is 0.5807, 594 of 1023, in all three
/// channels, alpha 3.
pub(crate) const PQ_WHITE: [u8; 4] = {
    let v: u32 = 594 | (594 << 10) | (594 << 20) | (3 << 30);
    v.to_le_bytes()
};

/// Overlay white in scRGB: 203 / 80 = 2.54, as a half (0x4114), alpha 1.0.
pub(crate) const SCRGB_WHITE: [u8; 8] = [0x14, 0x41, 0x14, 0x41, 0x14, 0x41, 0x00, 0x3C];

#[cfg(test)]
mod tests {
    use super::*;

    /// `cargo test -p defeat-gpu --lib hdr::tests::this_pc -- --ignored --nocapture`: whether
    /// this PC's screen is in HDR and what it says of itself.
    #[test]
    #[ignore]
    fn this_pc() {
        println!("HDR screen (least, peak, full-frame nits): {:?}", display());
    }

    #[test]
    fn overlay_whites_are_paper_white() {
        // ST 2084 of 203 nits.
        let (m1, m2, c1, c2, c3) = (0.159_301_76f64, 78.84375, 0.8359375, 18.851_562_5, 18.6875);
        let y = (f64::from(white_nits()) / 10_000.0).powf(m1);
        let v = ((c1 + c2 * y) / (1.0 + c3 * y)).powf(m2);
        let packed = u32::from_le_bytes(PQ_WHITE);
        assert_eq!(packed & 0x3FF, (v * 1023.0).round() as u32);
        assert_eq!(packed >> 30, 3);
        // 0x4114 as a half: 2^1 * (1 + 0x114 / 1024) = 2.5390625.
        let half = u16::from_le_bytes([SCRGB_WHITE[0], SCRGB_WHITE[1]]);
        let value = 2f64.powi(i32::from(half >> 10 & 0x1F) - 15) * (1.0 + f64::from(half & 0x3FF) / 1024.0);
        assert!((value - f64::from(white_nits()) / 80.0).abs() < 0.01);
    }
}

/// `cargo test -p defeat-gpu --lib hdr::rebar -- --ignored --nocapture`: whether this PC's card
/// takes GPU upload heaps (memory of the card the CPU writes directly, which needs Resizable
/// BAR): the ground for keeping title memory written by the CPU in the card's memory.
#[cfg(all(test, windows))]
mod rebar {
    use windows::Win32::Graphics::Direct3D::D3D_FEATURE_LEVEL_12_0;
    use windows::Win32::Graphics::Direct3D12::*;

    #[test]
    #[ignore]
    fn this_pc() {
        let mut device: Option<ID3D12Device> = None;
        // SAFETY: plain device creation and a feature query.
        unsafe {
            D3D12CreateDevice(None, D3D_FEATURE_LEVEL_12_0, &mut device).unwrap();
            let device = device.unwrap();
            let mut o16 = D3D12_FEATURE_DATA_D3D12_OPTIONS16::default();
            let asked = device.CheckFeatureSupport(
                D3D12_FEATURE_D3D12_OPTIONS16,
                (&raw mut o16).cast(),
                size_of_val(&o16) as u32,
            );
            println!("OPTIONS16 asked: {asked:?}; GPU upload heaps: {}", o16.GPUUploadHeapSupported.as_bool());
            // As `Host::gpu_upload_buffer` makes them: committed, GENERIC_READ, mapped, written.
            let heap = D3D12_HEAP_PROPERTIES { Type: D3D12_HEAP_TYPE_GPU_UPLOAD, ..Default::default() };
            let desc = D3D12_RESOURCE_DESC {
                Dimension: D3D12_RESOURCE_DIMENSION_BUFFER,
                Width: 4 << 20,
                Height: 1,
                DepthOrArraySize: 1,
                MipLevels: 1,
                SampleDesc: windows::Win32::Graphics::Dxgi::Common::DXGI_SAMPLE_DESC { Count: 1, Quality: 0 },
                Layout: D3D12_TEXTURE_LAYOUT_ROW_MAJOR,
                ..Default::default()
            };
            let mut buffer: Option<ID3D12Resource> = None;
            device.CreateCommittedResource(&heap, D3D12_HEAP_FLAG_NONE, &desc, D3D12_RESOURCE_STATE_GENERIC_READ, None, &mut buffer).unwrap();
            let buffer = buffer.unwrap();
            let mut data = std::ptr::null_mut();
            buffer.Map(0, Some(&D3D12_RANGE { Begin: 0, End: 0 }), Some(&mut data)).unwrap();
            std::ptr::write_bytes(data.cast::<u8>(), 0x5a, 4 << 20);
            println!("GPU upload buffer of 4 MiB made, mapped and written at {:#x}", buffer.GetGPUVirtualAddress());
        }
    }
}
