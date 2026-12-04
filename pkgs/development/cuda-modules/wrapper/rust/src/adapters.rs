//! Adapters for the command-line tools in the CUDA toolkit.

mod fatbinary;
mod frontend;
mod nvcc;
mod nvlink;
mod nvprune;
mod ptxas;

pub use fatbinary::fatbinary;
pub use frontend::frontend;
pub use nvcc::nvcc;
pub use nvlink::nvlink;
pub use nvprune::nvprune;
pub use ptxas::ptxas;

use std::io;
use tool_wrapper::files::{DirectEditError, DirectEditOutcome};
use tool_wrapper::process::RunReport;

fn edit_status(result: Result<DirectEditOutcome<RunReport>, DirectEditError>) -> io::Result<i32> {
    match result {
        Ok(DirectEditOutcome::Edited) => Ok(0),
        Ok(DirectEditOutcome::ProducerReturned(report)) => report.into_cli_status(),
        Err(error) => Err(io::Error::other(error)),
    }
}
