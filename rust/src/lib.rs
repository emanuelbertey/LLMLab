//! Núcleo Rust de lmmlab.
//!
//! Todo lo pesado vive acá y se expone a Dart por flutter_rust_bridge
//! (ver `api/`). La app Flutter es solo UI + orquestación.

pub mod api;

// El codegen de FRB gitignorea frb_generated.rs (se regenera en CI),
// así que solo existe si lo generaste.
#[cfg(not(frb_expand))]
mod frb_generated;

