//! Domain model: strict types, calendar arithmetic and errors.

pub mod dates;
pub mod error;
pub mod money;
pub mod types;

pub use error::{FaroError, FaroResult};
pub use types::*;
