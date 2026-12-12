//! Image processing for receipts and documents.

#[cfg(feature = "documents")]
pub mod pdf_preview;
#[cfg(feature = "imaging")]
pub mod receipt_enhancer;
