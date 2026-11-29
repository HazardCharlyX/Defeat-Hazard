fn main() {
    println!("cargo:rustc-link-arg-cdylib=/DELAYLOAD:defeat-probe-delayed.dll");
    println!("cargo:rustc-link-lib=delayimp");
}
