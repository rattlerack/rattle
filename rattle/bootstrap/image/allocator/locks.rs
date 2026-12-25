// Copyright 2026 RattleRack contributors
// SPDX-License-Identifier: Apache-2.0

//! The allocator's locks. They must not allocate, and std's do on macOS: each makes itself a block when it is first
//! locked. So there it takes the system's own lock, a number that is 0 while it is free.

#[cfg(not(target_os = "macos"))]
pub use std::sync::{Mutex, MutexGuard, PoisonError};

#[cfg(target_os = "macos")]
pub use macos::{Mutex, MutexGuard, PoisonError};

#[cfg(target_os = "macos")]
mod macos {
    use std::cell::UnsafeCell;
    use std::ops::{Deref, DerefMut};
    pub use std::sync::PoisonError;

    unsafe extern "C" {
        fn os_unfair_lock_lock(lock: *mut u32);
        fn os_unfair_lock_unlock(lock: *mut u32);
    }

    pub struct Mutex<T> {
        lock: UnsafeCell<u32>,
        value: UnsafeCell<T>,
    }

    // SAFETY: only the thread that has the lock reaches the value.
    unsafe impl<T: Send> Sync for Mutex<T> {}

    /// Its thread has the lock. The pointer keeps it on that thread, which alone may unlock.
    pub struct MutexGuard<'a, T>(&'a Mutex<T>, std::marker::PhantomData<*mut T>);

    impl<T> Mutex<T> {
        pub const fn new(value: T) -> Self {
            Mutex { lock: UnsafeCell::new(0), value: UnsafeCell::new(value) }
        }

        /// It never fails. A panic of the thread that has the lock doesn't spoil it, as `lock` in the allocator has it.
        pub fn lock(&self) -> Result<MutexGuard<'_, T>, PoisonError<MutexGuard<'_, T>>> {
            // SAFETY: the lock lives as long as `self`, and a static or borrowed one doesn't move while it is locked.
            unsafe { os_unfair_lock_lock(self.lock.get()) };
            Ok(MutexGuard(self, std::marker::PhantomData))
        }
    }

    impl<T> Deref for MutexGuard<'_, T> {
        type Target = T;

        fn deref(&self) -> &T {
            // SAFETY: this thread has the lock.
            unsafe { &*self.0.value.get() }
        }
    }

    impl<T> DerefMut for MutexGuard<'_, T> {
        fn deref_mut(&mut self) -> &mut T {
            // SAFETY: this thread has the lock, and `self` is borrowed alone.
            unsafe { &mut *self.0.value.get() }
        }
    }

    impl<T> Drop for MutexGuard<'_, T> {
        fn drop(&mut self) {
            // SAFETY: this thread locked it.
            unsafe { os_unfair_lock_unlock(self.0.lock.get()) };
        }
    }
}
