fn main() {
    println!("cargo:rerun-if-changed=csrc/ear.c");
    println!("cargo:rerun-if-changed=notewake.manifest");
    cc::Build::new().file("csrc/ear.c").include("../vendor/include").warnings(false).compile("ear");
    // The manifest makes UTF-8 the code page, so a speech model in C:\Users\Zoë opens.
    let windows = tauri_build::WindowsAttributes::new().app_manifest(include_str!("notewake.manifest"));
    tauri_build::try_build(tauri_build::Attributes::new().windows_attributes(windows)).expect("tauri build");
}
