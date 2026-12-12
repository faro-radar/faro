//! Thermal receipt enhancer.
//!
//! Thermal paper fades within months. This pipeline makes a phone photo of a
//! receipt legible for years:
//!
//! 1. decode + downscale to a bounded working size;
//! 2. Rec. 709 luminance;
//! 3. **illumination flattening**: divide by a large box-blurred background
//!    (integral image, O(1) per pixel) so shadows and uneven light vanish and
//!    the paper becomes uniformly white;
//! 4. **adaptive contrast stretch** between the 1st and 97th percentiles, with
//!    a gamma that deepens faded ink;
//! 5. light **unsharp mask** for crisp glyph edges;
//! 6. encode as compact grayscale PNG (or JPEG).

use std::io::Cursor;

use image::codecs::jpeg::JpegEncoder;
use image::imageops::FilterType;
use image::{DynamicImage, GrayImage, ImageEncoder, Luma};
use serde::{Deserialize, Serialize};

use crate::domain::{FaroError, FaroResult};

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case", tag = "format")]
pub enum OutputFormat {
    Png,
    Jpeg { quality: u8 },
}

#[derive(Debug, Clone, Copy, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct EnhanceOptions {
    /// Longest side of the working/output image.
    pub max_dimension: u32,
    pub output: OutputFormat,
    /// Gamma applied after the stretch (>1 darkens faded ink).
    pub ink_gamma: f32,
    /// Unsharp-mask strength.
    pub sharpen_amount: f32,
}

impl Default for EnhanceOptions {
    fn default() -> Self {
        Self {
            max_dimension: 2_000,
            output: OutputFormat::Png,
            ink_gamma: 1.6,
            sharpen_amount: 0.6,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct EnhancedReceipt {
    #[serde(skip)]
    pub bytes: Vec<u8>,
    pub width: u32,
    pub height: u32,
    pub mime_type: String,
    /// RMS contrast (std-dev of luminance in 0..1) before and after.
    pub contrast_before: f32,
    pub contrast_after: f32,
    pub output_bytes: usize,
}

fn rms_contrast(pixels: &[f32]) -> f32 {
    if pixels.is_empty() {
        return 0.0;
    }
    let n = pixels.len() as f64;
    let mean = pixels.iter().map(|p| f64::from(*p)).sum::<f64>() / n;
    let var = pixels
        .iter()
        .map(|p| {
            let d = f64::from(*p) - mean;
            d * d
        })
        .sum::<f64>()
        / n;
    var.sqrt() as f32
}

/// Box blur with radius `r` using a summed-area table (edges clamped).
fn box_blur(src: &[f32], width: usize, height: usize, r: usize) -> Vec<f32> {
    let stride = width + 1;
    let mut integral = vec![0.0f64; stride * (height + 1)];
    for y in 0..height {
        let mut row_sum = 0.0f64;
        for x in 0..width {
            row_sum += f64::from(src[y * width + x]);
            integral[(y + 1) * stride + x + 1] = integral[y * stride + x + 1] + row_sum;
        }
    }
    let mut out = vec![0.0f32; width * height];
    for y in 0..height {
        let y0 = y.saturating_sub(r);
        let y1 = (y + r + 1).min(height);
        for x in 0..width {
            let x0 = x.saturating_sub(r);
            let x1 = (x + r + 1).min(width);
            let sum = integral[y1 * stride + x1]
                - integral[y0 * stride + x1]
                - integral[y1 * stride + x0]
                + integral[y0 * stride + x0];
            let area = ((y1 - y0) * (x1 - x0)) as f64;
            out[y * width + x] = (sum / area) as f32;
        }
    }
    out
}

fn percentile(values: &[f32], p: f32) -> f32 {
    let mut histogram = [0u32; 256];
    for v in values {
        histogram[(v.clamp(0.0, 1.0) * 255.0).round() as usize] += 1;
    }
    let target = (values.len() as f32 * p).ceil() as u32;
    let mut acc = 0;
    for (bin, count) in histogram.iter().enumerate() {
        acc += count;
        if acc >= target.max(1) {
            return bin as f32 / 255.0;
        }
    }
    1.0
}

/// Enhances a receipt photo (JPEG/PNG/...) and returns the encoded result.
pub fn enhance_receipt(input: &[u8], options: EnhanceOptions) -> FaroResult<EnhancedReceipt> {
    if input.is_empty() {
        return Err(FaroError::Image("nessun dato immagine".into()));
    }
    if !(64..=8_000).contains(&options.max_dimension) {
        return Err(FaroError::Image(
            "dimensione massima fuori intervallo".into(),
        ));
    }
    let decoded = image::load_from_memory(input).map_err(|e| FaroError::Image(e.to_string()))?;
    let (w0, h0) = (decoded.width(), decoded.height());
    if w0 < 8 || h0 < 8 {
        return Err(FaroError::Image("immagine troppo piccola".into()));
    }
    let working: DynamicImage = if w0.max(h0) > options.max_dimension {
        decoded.resize(
            options.max_dimension,
            options.max_dimension,
            FilterType::Triangle,
        )
    } else {
        decoded
    };
    let rgb = working.to_rgb8();
    let (width, height) = (rgb.width() as usize, rgb.height() as usize);

    // 2. luminance
    let luma: Vec<f32> = rgb
        .pixels()
        .map(|p| {
            (0.2126 * f32::from(p[0]) + 0.7152 * f32::from(p[1]) + 0.0722 * f32::from(p[2])) / 255.0
        })
        .collect();
    let contrast_before = rms_contrast(&luma);

    // 3. illumination flattening
    let radius = (width.min(height) / 16).clamp(6, 96);
    let background = box_blur(&luma, width, height, radius);
    let flattened: Vec<f32> = luma
        .iter()
        .zip(&background)
        .map(|(v, bg)| (v / bg.max(0.04)).clamp(0.0, 1.0))
        .collect();

    // 4. adaptive stretch + ink gamma
    let lo = percentile(&flattened, 0.01);
    let hi = percentile(&flattened, 0.97).max(lo + 0.02);
    let gamma = options.ink_gamma.clamp(0.5, 3.0);
    let stretched: Vec<f32> = flattened
        .iter()
        .map(|v| ((v - lo) / (hi - lo)).clamp(0.0, 1.0).powf(gamma))
        .collect();

    // 5. unsharp mask
    let blurred = box_blur(&stretched, width, height, 1);
    let amount = options.sharpen_amount.clamp(0.0, 2.0);
    let sharpened: Vec<f32> = stretched
        .iter()
        .zip(&blurred)
        .map(|(v, b)| (v + amount * (v - b)).clamp(0.0, 1.0))
        .collect();
    let contrast_after = rms_contrast(&sharpened);

    // 6. encode
    let mut gray = GrayImage::new(width as u32, height as u32);
    for (index, pixel) in gray.pixels_mut().enumerate() {
        *pixel = Luma([(sharpened[index] * 255.0).round() as u8]);
    }
    let mut out = Vec::new();
    let mime = match options.output {
        OutputFormat::Png => {
            image::codecs::png::PngEncoder::new(&mut out)
                .write_image(
                    gray.as_raw(),
                    gray.width(),
                    gray.height(),
                    image::ExtendedColorType::L8,
                )
                .map_err(|e| FaroError::Image(e.to_string()))?;
            "image/png"
        }
        OutputFormat::Jpeg { quality } => {
            let mut cursor = Cursor::new(&mut out);
            JpegEncoder::new_with_quality(&mut cursor, quality.clamp(40, 95))
                .encode_image(&gray)
                .map_err(|e| FaroError::Image(e.to_string()))?;
            "image/jpeg"
        }
    };
    Ok(EnhancedReceipt {
        output_bytes: out.len(),
        bytes: out,
        width: width as u32,
        height: height as u32,
        mime_type: mime.to_owned(),
        contrast_before,
        contrast_after,
    })
}

/// Builds a synthetic faded thermal receipt (uneven light, low-contrast ink).
/// Used by tests, benchmarks and the in-app demo of the enhancer.
pub fn synthetic_faded_receipt(width: u32, height: u32) -> Vec<u8> {
    let img = image::RgbImage::from_fn(width, height, |x, y| {
        // paper: warm grey with a strong diagonal illumination gradient
        let light = 150.0
            + 80.0 * (x as f32 / width as f32) * 0.6
            + 80.0 * (y as f32 / height as f32) * 0.4;
        // "text lines": every 18 px a band of glyph-like blocks
        let line = (y / 18) % 2 == 0 && (y % 18) > 4 && (y % 18) < 13;
        let glyph = (x / 7) % 3 != 2 && x > width / 10 && x < width * 9 / 10;
        let ink = if line && glyph { 0.86 } else { 1.0 };
        let v = (light * ink).clamp(0.0, 255.0) as u8;
        image::Rgb([v, v.saturating_sub(4), v.saturating_sub(10)])
    });
    let mut bytes = Vec::new();
    image::codecs::png::PngEncoder::new(&mut bytes)
        .write_image(img.as_raw(), width, height, image::ExtendedColorType::Rgb8)
        .map(|_| bytes)
        .unwrap_or_default()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn enhancement_boosts_contrast_and_flattens_light() {
        let input = synthetic_faded_receipt(480, 640);
        let result = enhance_receipt(&input, EnhanceOptions::default()).expect("enhance");
        assert_eq!((result.width, result.height), (480, 640));
        assert_eq!(result.mime_type, "image/png");
        assert!(
            result.contrast_after > result.contrast_before * 2.5,
            "contrast {} → {}",
            result.contrast_before,
            result.contrast_after
        );
        let out = image::load_from_memory(&result.bytes)
            .expect("decodes")
            .to_luma8();
        // Paper corners (dark and bright illumination) both become near-white.
        let top_left = out.get_pixel(2, 2)[0];
        let bottom_right = out.get_pixel(477, 637)[0];
        assert!(
            top_left > 200 && bottom_right > 200,
            "{top_left} / {bottom_right}"
        );
        // Ink pixels end up much darker than paper.
        let ink = out.get_pixel(50, 8)[0]; // x=50 is inside a glyph block on a text line
        assert!(ink < 120, "ink value {ink}");
    }

    #[test]
    fn large_photos_are_downscaled_and_jpeg_works() {
        let input = synthetic_faded_receipt(900, 1_200);
        let options = EnhanceOptions {
            max_dimension: 600,
            output: OutputFormat::Jpeg { quality: 80 },
            ..EnhanceOptions::default()
        };
        let result = enhance_receipt(&input, options).expect("enhance");
        assert_eq!(result.height, 600);
        assert_eq!(result.width, 450);
        assert_eq!(result.mime_type, "image/jpeg");
        assert!(result.output_bytes > 0);
    }

    #[test]
    fn rejects_garbage_and_tiny_images() {
        assert!(matches!(
            enhance_receipt(b"not an image", EnhanceOptions::default()),
            Err(FaroError::Image(_))
        ));
        assert!(enhance_receipt(&[], EnhanceOptions::default()).is_err());
        let tiny = synthetic_faded_receipt(4, 4);
        assert!(enhance_receipt(&tiny, EnhanceOptions::default()).is_err());
    }

    #[test]
    fn box_blur_preserves_constant_images() {
        let flat = vec![0.5f32; 30 * 20];
        let blurred = box_blur(&flat, 30, 20, 4);
        assert!(blurred.iter().all(|v| (v - 0.5).abs() < 1e-6));
    }
}
