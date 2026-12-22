//! Android 原生桥接：为 Kotlin `KernelLoader` 提供 `memfd` 创建与写入能力。
//!
//! Android 10+ 对应用数据目录中的文件执行 dlopen 有 W^X 限制，`Os.memfdCreate` 又不是公开 SDK API，
//! 因此由 Rust 核心通过 syscall 创建匿名内存文件并拷入内核字节，Kotlin 侧再用
//! `System.load("/proc/self/fd/<fd>")` 加载独立更新内核。

#[cfg(target_os = "android")]
mod imp {
    use jni::objects::{JClass, JString};
    use jni::sys::jint;
    use jni::JNIEnv;

    /// `KernelLoader.nativeMemfdFromFile(path: String): Int`，成功返回 memfd，失败返回 -1。
    #[no_mangle]
    pub extern "system" fn Java_com_tierpulse_tierpulse_KernelLoader_nativeMemfdFromFile(
        mut env: JNIEnv,
        _class: JClass,
        path: JString,
    ) -> jint {
        let path: String = match env.get_string(&path) {
            Ok(s) => s.into(),
            Err(_) => return -1,
        };
        match memfd_from_file(&path) {
            Ok(fd) => fd,
            Err(_) => -1,
        }
    }

    fn memfd_from_file(path: &str) -> std::io::Result<jint> {
        use std::io::{Seek, SeekFrom};
        use std::os::unix::io::FromRawFd;

        let name = std::ffi::CString::new("tierpulse_kernel").unwrap_or_default();
        let raw = unsafe { libc::syscall(libc::SYS_memfd_create, name.as_ptr(), 0u32) };
        let fd = raw as i32;
        if fd < 0 {
            return Err(std::io::Error::last_os_error());
        }
        let mut dst = unsafe { std::fs::File::from_raw_fd(fd) };
        let mut src = std::fs::File::open(path)?;
        std::io::copy(&mut src, &mut dst)?;
        dst.sync_all()?;
        dst.seek(SeekFrom::Start(0))?;
        // memfd 默认权限为可写；dlopen 要求非可写，因此收紧为只读后保留 fd。
        let rc = unsafe { libc::fchmod(fd, 0o400) };
        if rc != 0 {
            return Err(std::io::Error::last_os_error());
        }
        std::mem::forget(dst);
        Ok(fd)
    }
}

#[cfg(not(target_os = "android"))]
mod imp {
    /// 非 Android 目标仅用于让 `cargo test` 在宿主机通过。
    #[no_mangle]
    pub extern "system" fn Java_com_tierpulse_tierpulse_KernelLoader_nativeMemfdFromFile(
        _a: *mut std::ffi::c_void,
        _b: *mut std::ffi::c_void,
        _c: *mut std::ffi::c_void,
    ) -> i32 {
        -1
    }
}
