mod file_list;
mod operands;
pub(crate) use operands::{Operands, operand_file};

use crate::files::InputFiles;
use crate::process::PreparedArgs;
use std::ffi::{CStr, OsStr};
use std::io;
use std::ops::ControlFlow;
use std::os::unix::ffi::OsStrExt;
use std::path::PathBuf;
pub use tool_wrapper::process::{Argument, Arguments};
use tool_wrapper::quoting::push_double_quoted;
use tool_wrapper::response::{self, Group, IncludeField, Limits, Syntax, option_group};
pub use tool_wrapper::response::{OptionArg, OptionKind as Kind};

pub(crate) fn options_file_words(text: &[u8]) -> io::Result<Arguments> {
    let (text, padding) = text.split_at(memchr::memchr(0, text).unwrap_or(text.len()));
    if padding.iter().any(|&byte| byte != 0) {
        return Err(io::Error::other(
            "a CUDA options file contains an interior NUL byte",
        ));
    }
    let incomplete = || io::Error::other("an options file ends in a backslash or a quotation");
    let mut words = Vec::new();
    let mut word = Vec::new();
    let mut quoted = false;
    let mut bytes = text.iter().copied();
    while let Some(byte) = bytes.next() {
        let byte = match byte {
            b'\\' => bytes.next().ok_or_else(incomplete)?,
            b'"' => {
                quoted = !quoted;
                byte
            }
            b' ' | b'\t' | b'\r' | b'\n' if !quoted => {
                finish_word(&mut word, &mut words);
                continue;
            }
            _ => byte,
        };
        // CUDA trims horizontal blanks before stripping quotes. Even an empty
        // pair of quotes therefore protects an adjacent blank on its inside.
        if !word.is_empty() || !matches!(byte, b' ' | b'\t') {
            word.push(byte);
        }
    }
    if quoted {
        return Err(incomplete());
    }
    finish_word(&mut word, &mut words);
    Ok(words)
}

fn finish_word(word: &mut Argument, words: &mut Arguments) {
    while matches!(word.last(), Some(b' ' | b'\t')) {
        word.pop();
    }
    if word.is_empty() {
        return;
    }
    let mut previous = 0;
    word.retain(|&byte| {
        let keep = byte != b'"' || previous == b'\\';
        previous = byte;
        keep
    });
    words.push(std::mem::take(word));
}

pub(crate) const OPTIONS_FILE: Kind = Kind::Files {
    separator: Some(b','),
};

pub fn classify(name: &[u8], has_operand: impl FnOnce(&[u8]) -> bool) -> Kind {
    match name {
        b"-optf" | b"--options-file" => OPTIONS_FILE,
        _ if has_operand(name) => Kind::Operand,
        _ => Kind::Plain,
    }
}

pub fn informational(name: &[u8]) -> bool {
    matches!(name, b"-h" | b"--help" | b"-V" | b"--version")
}

struct Options<F> {
    classify: F,
}

impl<F: Fn(&[u8], Option<&[u8]>) -> io::Result<Kind>> Syntax for Options<F> {
    type Word<'a> = OptionArg<'a>;

    const STAGED_NAME: &'static CStr = c"cuda-options";

    fn next<'a>(&self, words: &'a [Argument]) -> io::Result<Group<'a, Self::Word<'a>>> {
        option_group(words, &self.classify).map_err(|error| match error {
            response::OptionError::Classify(error) => error,
            response::OptionError::Empty => {
                io::Error::new(io::ErrorKind::InvalidInput, "expected an option")
            }
            response::OptionError::MissingValue(name) => io::Error::new(
                io::ErrorKind::InvalidInput,
                format!("{:?} is missing its value", OsStr::from_bytes(name)),
            ),
        })
    }

    fn next_file(
        &self,
        input: &[u8],
        separator: Option<u8>,
        cursor: usize,
    ) -> io::Result<Option<IncludeField>> {
        if separator == Some(b',') {
            file_list::next(input, cursor)
        } else {
            Ok(IncludeField::plain(input, separator, cursor))
        }
    }

    fn encode_file(&self, path: Vec<u8>, separator: Option<u8>) -> Option<Vec<u8>> {
        // Staged descriptor paths already spell one literal field.
        let field = self.next_file(&path, separator, 0).ok()??;
        (field.decoded.is_none() && field.span == (0..path.len()) && !path.contains(&0))
            .then_some(path)
    }

    fn decode(&self, contents: &[u8]) -> io::Result<Arguments> {
        options_file_words(contents)
    }

    fn encode(&self, words: &[Argument]) -> Vec<u8> {
        let mut encoded = Vec::new();
        for word in words {
            // Closing a quote immediately after a decoded backslash makes the
            // quote literal. Place terminal backslashes outside the quote pair.
            let end = word
                .iter()
                .rposition(|&byte| byte != b'\\')
                .map_or(0, |i| i + 1);
            push_double_quoted(&mut encoded, &word[..end]);
            for _ in &word[end..] {
                encoded.extend_from_slice(&[b'\\'; 2]);
            }
            encoded.push(b'\n');
        }
        encoded
    }

    fn can_encode(&self, value: &[u8]) -> bool {
        !value.contains(&0)
            && !value.starts_with(b"\"")
            && value
                .windows(2)
                .all(|pair| pair[1] != b'"' || pair[0] == b'\\')
    }
}

pub(crate) fn visit_options_until(
    args: &[Argument],
    classify: impl Fn(&[u8], Option<&[u8]>) -> io::Result<Kind>,
    visit: impl FnMut(OptionArg<'_>) -> ControlFlow<()>,
) -> io::Result<ControlFlow<()>> {
    response::visit_until(args, Options { classify }, Limits::default(), visit)
        .map_err(response::Error::into_io_error)
}

pub fn last_output(args: &[Argument], free_form_operands: &[&[u8]]) -> io::Result<Option<PathBuf>> {
    let is_output = |name: &[u8]| matches!(name, b"-o" | b"--output-file");
    let mut output = None;
    let query = visit_options_until(
        args,
        |name, _| {
            Ok(classify(name, |name| {
                is_output(name) || free_form_operands.contains(&name)
            }))
        },
        |arg| {
            if informational(arg.name) {
                return ControlFlow::Break(());
            }
            if is_output(arg.name) {
                output = Some(PathBuf::from(OsStr::from_bytes(arg.value)));
            }
            ControlFlow::Continue(())
        },
    )?;
    Ok(if query.is_break() { None } else { output })
}

pub fn rewrite_options(
    args: &[Argument],
    classify: impl Fn(&[u8]) -> Kind,
    mut rewrite: impl FnMut(&OptionArg<'_>, &mut InputFiles) -> io::Result<Option<Argument>>,
) -> io::Result<Option<PreparedArgs>> {
    rewrite_options_until(
        args,
        |name, _| Ok(classify(name)),
        |arg, files| rewrite(arg, files).map(ControlFlow::Continue),
    )
}

pub(crate) fn rewrite_options_until(
    args: &[Argument],
    classify: impl Fn(&[u8], Option<&[u8]>) -> io::Result<Kind>,
    mut rewrite: impl FnMut(
        &OptionArg<'_>,
        &mut InputFiles,
    ) -> io::Result<ControlFlow<(), Option<Argument>>>,
) -> io::Result<Option<PreparedArgs>> {
    response::rewrite_until(
        args,
        Options { classify },
        Limits::default(),
        |arg, files| rewrite(&arg, files),
    )
    .map_err(response::Error::into_io_error)
}

#[test]
fn encoded_cuda_words_round_trip_through_the_options_reader() {
    let syntax = Options {
        classify: |_: &[u8], _: Option<&[u8]>| Ok(Kind::Plain),
    };
    let mut words = vec![Vec::new()];
    // Every byte on its own and up to four interacting quote, blank and
    // backslash bytes. One response also checks the boundaries between words.
    words.extend((1..=u8::MAX).map(|b| vec![b]));
    let mut level = vec![Vec::new()];
    for _ in 0..4 {
        let mut next = Vec::new();
        for prefix in level {
            for &byte in b" a\t\r\n\\\"" {
                let mut word = prefix.clone();
                word.push(byte);
                next.push(word);
            }
        }
        words.extend(next.iter().cloned());
        level = next;
    }
    assert!(!syntax.can_encode(b"\0"));
    assert!(!syntax.can_encode(b"x\""));
    assert!(syntax.can_encode(br#"x\""#));
    words.retain(|word| syntax.can_encode(word));
    let actual = syntax.decode(&syntax.encode(&words)).unwrap();
    assert_eq!(actual.len(), words.len());
    for (decoded, original) in actual.iter().zip(&words) {
        assert_eq!(decoded, original);
    }
}
