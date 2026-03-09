#![cfg_attr(not(feature = "std"), no_std)]

extern crate alloc;

pub mod basket_solver;
pub mod orbital_math;
pub mod tick_engine;
pub mod wad_math;

use alloy_primitives::U256;

pub const WAD: U256 = U256::from_limbs([1_000_000_000_000_000_000, 0, 0, 0]);

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum MathError {
    DivisionByZero,
    Overflow,
    InvalidDimension,
    InvalidInput,
    InvalidBasket,
    InvariantNotSolved,
}
