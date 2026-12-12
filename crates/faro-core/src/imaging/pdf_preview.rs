//! PDF proofs (invoices, contracts, warranties) rendered page by page.
//!
//! The whole path is pure Rust ([`hayro`]): no platform PDF view, no WebView,
//! the same pixels on iOS and Android. Pages are rasterized on demand at the
//! requested size, so a long contract never sits decoded in memory.

use std::io::Cursor;
use std::panic::{AssertUnwindSafe, catch_unwind};

use hayro::hayro_interpret::InterpreterSettings;
use hayro::hayro_syntax::Pdf;
use hayro::vello_cpu::color::palette::css::WHITE;
use hayro::{PixmapSettings, RenderCache, RenderSettings, render};
use image::{ExtendedColorType, ImageEncoder, codecs::png::PngEncoder};

use crate::domain::{FaroError, FaroResult};

/// Larger files are refused before being parsed.
pub const MAX_PDF_BYTES: usize = 64 * 1024 * 1024;
/// Longest side of a rendered page, in pixels.
pub const MIN_DIMENSION: u32 = 64;
pub const MAX_DIMENSION: u32 = 4_096;

/// One page as an opaque PNG on white paper.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct PdfPageImage {
    pub png: Vec<u8>,
    pub width: u32,
    pub height: u32,
    /// Zero-based index of this page.
    pub page: u32,
    pub page_count: u32,
}

fn unreadable(reason: &str) -> FaroError {
    FaroError::Image(format!("PDF non leggibile: {reason}"))
}

/// Third-party parsing of a user-supplied file: a panic on a malformed
/// document becomes an ordinary error, as everywhere else in the engine.
fn contained<T>(work: impl FnOnce() -> FaroResult<T>) -> FaroResult<T> {
    catch_unwind(AssertUnwindSafe(work)).unwrap_or_else(|_| Err(unreadable("struttura non valida")))
}

fn open(bytes: Vec<u8>) -> FaroResult<Pdf> {
    if bytes.len() > MAX_PDF_BYTES {
        return Err(unreadable("file troppo grande"));
    }
    if !bytes
        .windows(5)
        .take(1_024)
        .any(|window| window == b"%PDF-")
    {
        return Err(unreadable("intestazione mancante"));
    }
    let pdf = Pdf::new(bytes).map_err(|error| unreadable(&error.to_string()))?;
    if pdf.pages().is_empty() {
        return Err(unreadable("nessuna pagina"));
    }
    Ok(pdf)
}

/// Number of pages of a PDF.
pub fn page_count(bytes: Vec<u8>) -> FaroResult<u32> {
    contained(|| Ok(open(bytes)?.pages().len() as u32))
}

/// Renders page `page` (zero-based) so that its longest side measures
/// `max_dimension` pixels.
pub fn render_page(bytes: Vec<u8>, page: u32, max_dimension: u32) -> FaroResult<PdfPageImage> {
    contained(|| {
        let pdf = open(bytes)?;
        let pages = pdf.pages();
        let page_count = pages.len() as u32;
        let source = pages
            .get(page as usize)
            .ok_or_else(|| unreadable(&format!("pagina {} di {page_count}", page + 1)))?;

        let (width, height) = source.render_dimensions();
        let target = max_dimension.clamp(MIN_DIMENSION, MAX_DIMENSION) as f32;
        let scale = target / width.max(height).max(1.0);
        let pixmap = render(
            source,
            &RenderCache::new(),
            &InterpreterSettings::default(),
            &RenderSettings::default(),
            &PixmapSettings {
                x_scale: scale,
                y_scale: scale,
                bg_color: WHITE,
            },
        );

        let (width, height) = (u32::from(pixmap.width()), u32::from(pixmap.height()));
        if width == 0 || height == 0 {
            return Err(unreadable("pagina senza dimensioni"));
        }
        // Painted on opaque white: alpha carries no information.
        let rgb: Vec<u8> = pixmap
            .data_as_u8_slice()
            .as_chunks::<4>()
            .0
            .iter()
            .flat_map(|[r, g, b, _]| [*r, *g, *b])
            .collect();
        let mut png = Vec::new();
        PngEncoder::new(Cursor::new(&mut png))
            .write_image(&rgb, width, height, ExtendedColorType::Rgb8)
            .map_err(|error| FaroError::Image(error.to_string()))?;
        Ok(PdfPageImage {
            png,
            width,
            height,
            page,
            page_count,
        })
    })
}

/// A small, valid, two-page A4 invoice: used by tests, benchmarks and the
/// Flutter bridge tests, so no personal document ever enters the repository.
pub fn synthetic_invoice_pdf() -> Vec<u8> {
    let stream = |text: &str| format!("<< /Length {} >>\nstream\n{text}\nendstream", text.len());
    let first = "BT /F1 28 Tf 72 740 Td (FATTURA 2026/118) Tj ET\n\
                 BT /F1 14 Tf 72 700 Td (Cuffie WH-1000XM6   299,00 EUR) Tj ET\n\
                 0 0 0 rg 72 600 200 40 re f";
    let second = "BT /F1 20 Tf 72 740 Td (Condizioni di garanzia) Tj ET";
    let page = |content: u32| {
        format!(
            "<< /Type /Page /Parent 2 0 R /MediaBox [0 0 595 842] \
             /Resources << /Font << /F1 7 0 R >> >> /Contents {content} 0 R >>"
        )
    };
    let objects = [
        "<< /Type /Catalog /Pages 2 0 R >>".to_owned(),
        "<< /Type /Pages /Kids [3 0 R 4 0 R] /Count 2 >>".to_owned(),
        page(5),
        page(6),
        stream(first),
        stream(second),
        "<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>".to_owned(),
    ];
    let mut out = b"%PDF-1.4\n".to_vec();
    let mut offsets = Vec::with_capacity(objects.len());
    for (index, object) in objects.iter().enumerate() {
        offsets.push(out.len());
        out.extend_from_slice(format!("{} 0 obj\n{object}\nendobj\n", index + 1).as_bytes());
    }
    let xref = out.len();
    out.extend_from_slice(
        format!("xref\n0 {}\n0000000000 65535 f \n", objects.len() + 1).as_bytes(),
    );
    for offset in offsets {
        out.extend_from_slice(format!("{offset:010} 00000 n \n").as_bytes());
    }
    out.extend_from_slice(
        format!(
            "trailer\n<< /Size {} /Root 1 0 R >>\nstartxref\n{xref}\n%%EOF\n",
            objects.len() + 1
        )
        .as_bytes(),
    );
    out
}

#[cfg(test)]
mod tests {
    use super::*;

    fn pixels(page: &PdfPageImage) -> image::GrayImage {
        image::load_from_memory(&page.png)
            .expect("valid png")
            .to_luma8()
    }

    #[test]
    fn renders_each_page_on_white_paper() {
        let pdf = synthetic_invoice_pdf();
        assert_eq!(page_count(pdf.clone()).expect("count"), 2);

        let first = render_page(pdf.clone(), 0, 842).expect("first page");
        assert_eq!((first.width, first.height), (595, 842));
        assert_eq!((first.page, first.page_count), (0, 2));
        let gray = pixels(&first);
        assert_eq!(gray.get_pixel(5, 5).0[0], 255, "paper is white");
        // The filled box: x 72..272, y 600..640 from the bottom.
        assert_eq!(gray.get_pixel(150, 842 - 620).0[0], 0, "box is black");
        // The title line has ink, the empty half of the page has none.
        let ink = |x0: u32, x1: u32, y0: u32, y1: u32| {
            (y0..y1)
                .flat_map(|y| (x0..x1).map(move |x| (x, y)))
                .filter(|(x, y)| gray.get_pixel(*x, *y).0[0] < 128)
                .count()
        };
        assert!(ink(72, 320, 80, 110) > 200, "title is readable");
        assert_eq!(ink(0, 595, 400, 800), 0);

        let second = render_page(pdf, 1, 842).expect("second page");
        assert_ne!(first.png, second.png);
    }

    #[test]
    fn scales_to_the_requested_size_within_limits() {
        let pdf = synthetic_invoice_pdf();
        let zoomed = render_page(pdf.clone(), 0, 1_684).expect("2x");
        assert_eq!((zoomed.width, zoomed.height), (1_190, 1_684));
        let tiny = render_page(pdf.clone(), 0, 1).expect("clamped up");
        assert_eq!(tiny.height, MIN_DIMENSION);
        let huge = render_page(pdf, 0, u32::MAX).expect("clamped down");
        assert_eq!(huge.height, MAX_DIMENSION);
    }

    #[test]
    fn broken_files_are_errors_not_panics() {
        let pdf = synthetic_invoice_pdf();
        for bytes in [
            Vec::new(),
            b"non e' un pdf".to_vec(),
            b"%PDF-1.7".to_vec(),
            pdf[..200].to_vec(),
        ] {
            let error = page_count(bytes).expect_err("must fail");
            assert!(error.to_string().contains("PDF non leggibile"), "{error}");
        }
        let error = render_page(pdf, 2, 800).expect_err("page out of range");
        assert!(error.to_string().contains("pagina 3 di 2"), "{error}");
    }
}
