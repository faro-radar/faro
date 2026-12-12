# faro_native

Flutter FFI plugin that compiles `crates/faro-ffi` (the FARO Rust engine bridge)
with [cargokit](https://github.com/irondash/cargokit) during `flutter build`:
`libfaro_ffi.so` for Android ABIs, `libfaro_ffi.a` (force-loaded) on iOS.
