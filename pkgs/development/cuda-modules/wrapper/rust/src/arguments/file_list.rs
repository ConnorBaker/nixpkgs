//! The comma-separated filename operand of a CUDA options-file directive.

use memchr::memchr2_iter;
use std::{io, ops::Range};
use tool_wrapper::response::IncludeField;

fn trimmed(bytes: &[u8]) -> Range<usize> {
    let nonblank = |&b: &u8| !matches!(b, b' ' | b'\t');
    match (
        bytes.iter().position(nonblank),
        bytes.iter().rposition(nonblank),
    ) {
        (Some(first), Some(last)) => first..last + 1,
        _ => 0..0,
    }
}

pub(super) fn next(input: &[u8], mut cursor: usize) -> io::Result<Option<IncludeField>> {
    while cursor < input.len() {
        let remaining = &input[cursor..];
        let mut quoted = false;
        let mut start = 0;
        let mut name = Vec::new();
        let mut end = remaining.len();
        for i in memchr2_iter(b',', b'"', remaining) {
            if remaining[i] == b',' {
                if !quoted {
                    end = i;
                    break;
                }
            } else if !quoted || remaining[i - 1] != b'\\' {
                // Inside quotes a backslash keeps the following quote literal.
                name.extend_from_slice(&remaining[start..i]);
                start = i + 1;
                quoted = !quoted;
            }
        }
        if quoted {
            return Err(io::Error::other(
                "stray double quote in CUDA options-file list",
            ));
        }

        let raw = &remaining[..end];
        let field = trimmed(raw);
        let span = cursor + field.start..cursor + field.end;
        cursor += end + usize::from(end < remaining.len());
        if span.is_empty() {
            continue;
        }
        let decoded = if start == 0 {
            None
        } else {
            name.extend_from_slice(&raw[start..]);
            let keep = trimmed(&name);
            if keep.is_empty() {
                continue;
            }
            name.copy_within(keep.clone(), 0);
            name.truncate(keep.len());
            Some(name)
        };
        return Ok(Some(IncludeField {
            span,
            next: cursor,
            decoded,
        }));
    }
    Ok(None)
}

#[test]
fn list_fields_keep_their_positions_and_quoted_bytes() {
    let input = b", \"\" ,  \"a,b\"  , \tX\xff , \" \" , \"c\\\"d\" , \"";
    let first = next(input, 0).unwrap().unwrap();
    assert_eq!(&input[first.span], br#""a,b""#);
    assert_eq!(first.decoded.as_deref(), Some(b"a,b".as_slice()));
    let second = next(input, first.next).unwrap().unwrap();
    assert_eq!(&input[second.span], b"X\xff");
    assert!(second.decoded.is_none());
    let third = next(input, second.next).unwrap().unwrap();
    assert_eq!(&input[third.span], br#""c\"d""#);
    assert_eq!(third.decoded.as_deref(), Some(br#"c\"d"#.as_slice()));
    assert!(next(input, third.next).is_err());
}
