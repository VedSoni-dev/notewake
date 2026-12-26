//! Everything in Notewake that does not touch a window or a sound card. Ported from the Mac app's NotewakeKit.
pub mod engines;
pub mod fetch;
pub mod lane;
pub mod library;
pub mod mcp;
pub mod models;
pub mod promises;
pub mod store;
pub mod writer;

pub use engines::{Engine, Fail};
pub use library::Library;
pub use models::*;
pub use writer::{Template, Writer};
