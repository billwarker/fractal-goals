//! Locks that outlive a panic. A command that panicked while holding one leaves its data as it
//! was; every other command must still run, or one bug would stop the app saving anything.

use std::sync::{Mutex, MutexGuard, PoisonError};

pub trait Held<T> {
    fn held(&self) -> MutexGuard<'_, T>;
}

impl<T> Held<T> for Mutex<T> {
    fn held(&self) -> MutexGuard<'_, T> {
        self.lock().unwrap_or_else(PoisonError::into_inner)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_panic_while_held_does_not_stop_later_commands() {
        let shared = std::sync::Arc::new(Mutex::new(1));
        let poisoner = shared.clone();
        let _ = std::thread::spawn(move || {
            let _guard = poisoner.lock().unwrap();
            panic!("a bug in one command");
        })
        .join();
        assert!(shared.is_poisoned());
        *shared.held() += 1;
        assert_eq!(*shared.held(), 2);
    }
}
