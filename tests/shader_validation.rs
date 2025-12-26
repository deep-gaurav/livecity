#[cfg(test)]
mod tests {
    use std::fs;
    use std::path::PathBuf;

    #[test]
    fn validate_wgsl_shaders() {
        let shader_dir = PathBuf::from(env!("CARGO_MANIFEST_DIR")).join("src");
        let shader_files = fs::read_dir(shader_dir).unwrap();

        for entry in shader_files {
            let entry = entry.unwrap();
            let path = entry.path();
            if let Some(ext) = path.extension() {
                if ext == "wgsl" {
                    println!("Validating {:?}", path);
                    let source = fs::read_to_string(&path).unwrap();
                    let module = naga::front::wgsl::parse_str(&source);
                    match module {
                        Ok(module) => {
                            // thorough validation
                            let mut validator = naga::valid::Validator::new(
                                naga::valid::ValidationFlags::all(),
                                naga::valid::Capabilities::all(),
                            );
                            if let Err(e) = validator.validate(&module) {
                                panic!("Validation failed for {:?}:\n{:?}", path, e);
                            }
                        }
                        Err(e) => {
                            e.emit_to_stderr(&source);
                            panic!("Failed to parse WGSL");
                        }
                    }
                }
            }
        }
    }
}
