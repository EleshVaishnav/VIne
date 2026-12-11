//! Residency: one `MTLResidencySet` per queue holds every allocation the
//! Windows side made, so command buffers need no `useResource` per draw
//! (#221: the stalls under D3DMetal look like residency). Additions and
//! removals come in batches and are committed together.

use std::ffi::CStr;
use std::sync::OnceLock;

use crate::objc::{Id, Sel, objc_autoreleasePoolPop, objc_autoreleasePoolPush, objc_getClass, sel};

/// A batch of changes to a queue's residency set, as both sides lay it out
/// (`victory_metal::ResidencyParams`).
#[repr(C)]
pub struct ResidencyParams {
    /// In: `id<MTLDevice>` and `id<MTLCommandQueue>`.
    pub device: u64,
    pub queue: u64,
    /// In and out: the set, made here (and added to the queue) when 0.
    pub set: u64,
    /// In: allocations (`id<MTLAllocation>`) to add, then to remove.
    pub add: *const u64,
    pub adds: u64,
    pub remove: *const u64,
    pub removes: u64,
    /// Out: why it failed, NUL-terminated.
    pub error: [u8; 256],
}

const _: () = assert!(size_of::<ResidencyParams>() == 312);

/// Prevents macOS App Nap from throttling render/submit threads in-process.
fn suppress_app_nap() {
    static ONCE: std::sync::Once = std::sync::Once::new();
    ONCE.call_once(|| unsafe {
        // NSActivityUserInitiated | NSActivityLatencyCritical (NSActivityUserInteractive)
        const ACTIVITY_USER_INTERACTIVE: u64 = 0x00FF_FFFF | (1 << 20) | 0xFF_0000_0000;
        let info_cls = objc_getClass(c"NSProcessInfo".as_ptr());
        let str_cls = objc_getClass(c"NSString".as_ptr());
        if info_cls.is_null() || str_cls.is_null() {
            return;
        }
        let info = send!(info_cls, c"processInfo"; -> Id);
        let reason = send!(
            str_cls,
            c"stringWithUTF8String:",
            c"VIne real-time Metal workload".as_ptr() => *const std::ffi::c_char;
            -> Id
        );
        if info.is_null() || reason.is_null() {
            return;
        }
        let token = send!(
            info,
            c"beginActivityWithOptions:reason:",
            ACTIVITY_USER_INTERACTIVE => u64,
            reason => Id;
            -> Id
        );
        if !token.is_null() {
            // Intentionally retained for process lifetime so App Nap stays off.
            send!(token, c"retain"; -> Id);
        }
    });
}

/// Whether allocations bind per command buffer (`[MTLCommandBuffer useResidencySet:]`)
/// rather than queue-wide (`[MTLCommandQueue addResidencySet:]`). Opt out with
/// `VICTORY_D3D12_PER_CB_RESIDENCY=0`.
pub fn per_cb_enabled(queue: u64) -> bool {
    if std::env::var("VICTORY_D3D12_PER_CB_RESIDENCY").is_ok_and(|v| v.trim() == "0") {
        return false;
    }
    static SUPPORTED: OnceLock<bool> = OnceLock::new();
    *SUPPORTED.get_or_init(|| {
        if queue == 0 {
            return false;
        }
        // SAFETY: creating a disposable autoreleased command buffer and probing `useResidencySet:`.
        unsafe {
            let pool = objc_autoreleasePoolPush();
            let cb = send!(queue as Id, c"commandBuffer"; -> Id);
            let ok = !cb.is_null()
                && send!(cb, c"respondsToSelector:", sel(c"useResidencySet:") => Sel; -> u8) != 0;
            objc_autoreleasePoolPop(pool);
            ok
        }
    })
}

/// Attaches non-zero `MTLResidencySet` handles in `sets` to `cmdbuf` via
/// `[MTLCommandBuffer useResidencySet:]`.
///
/// # Safety
/// `cmdbuf` must be a live `MTLCommandBuffer` and every non-zero entry in `sets`
/// must be a live `MTLResidencySet`.
pub unsafe fn attach(cmdbuf: Id, sets: &[u64]) {
    if cmdbuf.is_null() {
        return;
    }
    for &set in sets {
        if set != 0 {
            // SAFETY: caller guarantees `cmdbuf` and `set` are live Metal objects.
            unsafe { send!(cmdbuf, c"useResidencySet:", set as Id => Id; -> ()) };
        }
    }
}

/// Applies `p`, making the set first if there is none.
///
/// # Safety
/// `p`'s device, queue, set and allocations are live Metal objects, and its
/// arrays hold as many as their counts say.
pub unsafe fn apply(p: &mut ResidencyParams) -> Result<(), String> {
    // SAFETY: Objective-C messages with their methods' signatures (macOS
    // 15's residency sets), on the caller's objects.
    unsafe {
        let pool = objc_autoreleasePoolPush();
        suppress_app_nap();
        let result = (|| {
            if p.set == 0 {
                let class = objc_getClass(c"MTLResidencySetDescriptor".as_ptr());
                if class.is_null() {
                    return Err("this Metal has no residency sets".to_string());
                }
                let desc = send!(send!(class, c"alloc"; -> Id), c"init"; -> Id);
                send!(desc, c"setInitialCapacity:", 4096u64 => u64; -> ());
                let mut error: Id = std::ptr::null_mut();
                let set = send!(
                    p.device as Id,
                    c"newResidencySetWithDescriptor:error:",
                    desc => Id,
                    &raw mut error => *mut Id;
                    -> Id
                );
                send!(desc, c"release"; -> ());
                if set.is_null() {
                    return Err(describe(error));
                }
                if !per_cb_enabled(p.queue) {
                    send!(p.queue as Id, c"addResidencySet:", set => Id; -> ());
                }
                p.set = set as u64;
            }
            let set = p.set as Id;
            if p.adds > 0 {
                send!(set, c"addAllocations:count:", p.add => *const u64, p.adds => u64; -> ());
            }
            if p.removes > 0 {
                send!(set, c"removeAllocations:count:", p.remove => *const u64, p.removes => u64; -> ());
            }
            send!(set, c"commit"; -> ());
            Ok(())
        })();
        objc_autoreleasePoolPop(pool);
        result
    }
}

/// An `NSError`'s description, or a generic one.
///
/// # Safety
/// `error` is null or an `NSError`.
unsafe fn describe(error: Id) -> String {
    if error.is_null() {
        return "Metal refused the residency set".to_string();
    }
    // SAFETY: NSError and NSString methods with their signatures.
    unsafe {
        let text = send!(error, c"localizedDescription"; -> Id);
        let s = send!(text, c"UTF8String"; -> *const std::ffi::c_char);
        if s.is_null() {
            "Metal refused the residency set".to_string()
        } else {
            CStr::from_ptr(s).to_string_lossy().into_owned()
        }
    }
}
