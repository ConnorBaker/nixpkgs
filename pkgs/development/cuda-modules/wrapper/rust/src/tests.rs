use crate::path_prefix_map::PathPrefixMap;
use crate::ptx::normalize_source_info;

#[cfg(feature = "wrapper")]
#[test]
fn nvidia_option_quoting_preserves_raw_path_bytes() {
    use crate::arguments::options_file_words;

    let options = b"-o \"output \xff\"\r\n\"escaped\\\"quote\"\t\"\" a\x0bb\x0cc";
    let words = options_file_words(options).unwrap();
    assert_eq!(
        words,
        [
            b"-o".as_slice(),
            b"output \xff",
            b"escapedquote",
            b"",
            b"a\x0bb\x0cc"
        ]
    );
    assert_eq!(
        options_file_words(b"-o a\0\0").unwrap(),
        [b"-o".as_slice(), b"a"]
    );
    assert!(options_file_words(b"\0").unwrap().is_empty());
    assert!(options_file_words(b"-o a\0ignored\nb").is_err());
}

#[cfg(feature = "wrapper")]
#[test]
fn cuda_options_trim_blanks_before_removing_quotes() {
    use crate::arguments::options_file_words;

    let options = br#"\ A\   "A "  A\ ""  ""\ A  A\ B  A\\\"B  "A\\""#;
    assert_eq!(
        options_file_words(options).unwrap(),
        [
            b"A".as_slice(),
            b"A ",
            b"A ",
            b" A",
            b"A B",
            br#"A\"B"#,
            br#"A\""#
        ]
    );
    assert_eq!(options_file_words(b"\\\tA\\\t \t\\\t").unwrap(), [b"A"]);
    assert!(options_file_words(b"x\\").is_err());
    assert!(options_file_words(b"\"x").is_err());
}

#[test]
fn ptx_only_rewrites_file_directives() {
    let paths = PathPrefixMap::parse(b"/canonical=/root:/override=/root:/other=/other").unwrap();
    let source = b".version 8.0\n/* .file 1 \"/root/ignored\" */\n.file 2 \"/root/\xff\"\n.file 3 \"/other/keep\" , 0x0U, 99";
    let expected = b".version 8.0\n/* .file 1 \"/root/ignored\" */\n.file 2 \"/override/\xff\", 1, 0\n.file 3 \"/other/keep\" , 1, 99";
    assert_eq!(
        normalize_source_info(source, &paths, true)
            .unwrap()
            .as_deref(),
        Some(expected.as_slice()),
    );
    assert_eq!(normalize_source_info(expected, &paths, true).unwrap(), None);
}
