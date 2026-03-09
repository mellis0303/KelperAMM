#![cfg_attr(not(any(test, feature = "export-abi")), no_main)]
#![cfg_attr(not(any(test, feature = "export-abi")), no_std)]

#[macro_use]
extern crate alloc;

use alloc::vec::Vec;

use stylus_sdk::alloy_primitives::{I256, U256};
use stylus_sdk::prelude::*;

#[entrypoint]
#[storage]
pub struct OrbitalMathStylus {}

#[allow(non_snake_case)]
#[public]
impl OrbitalMathStylus {
    pub fn solveSwap(
        &self,
        xi: U256,
        xj: U256,
        sumX: U256,
        sumX2: U256,
        dNet: U256,
        n: u16,
        rInt: U256,
        kBound: U256,
        wBound: U256,
    ) -> Result<(U256, U256, U256), Vec<u8>> {
        koamm_stylus_math::orbital_math::solve_swap(
            xi, xj, sumX, sumX2, dNet, n, rInt, kBound, wBound,
        )
        .map_err(|e| format_error("solveSwap", e))
    }

    pub fn evaluateInvariant(
        &self,
        sumX: U256,
        sumX2: U256,
        n: u16,
        rInt: U256,
        kBound: U256,
        wBound: U256,
    ) -> Result<(I256, U256), Vec<u8>> {
        koamm_stylus_math::orbital_math::evaluate_invariant(sumX, sumX2, n, rInt, kBound, wBound)
            .map_err(|e| format_error("evaluateInvariant", e))
    }

    pub fn marginalPrice(&self, xi: U256, xj: U256, rInt: U256) -> Result<U256, Vec<u8>> {
        koamm_stylus_math::orbital_math::marginal_price(xi, xj, rInt)
            .map_err(|e| format_error("marginalPrice", e))
    }

    pub fn computeFee(
        &self,
        sumX: U256,
        sumX2: U256,
        sumXPost: U256,
        sumX2Post: U256,
        n: u16,
        f0: U256,
        f1: U256,
        f2: U256,
    ) -> Result<U256, Vec<u8>> {
        koamm_stylus_math::orbital_math::compute_fee(
            sumX, sumX2, sumXPost, sumX2Post, n, f0, f1, f2,
        )
        .map_err(|e| format_error("computeFee", e))
    }

    pub fn solveSwapWithFee(
        &self,
        xi: U256,
        xj: U256,
        sumX: U256,
        sumX2: U256,
        dGross: U256,
        n: u16,
        rInt: U256,
        kBound: U256,
        wBound: U256,
        f0: U256,
        f1: U256,
        f2: U256,
    ) -> Result<(U256, U256, U256, U256), Vec<u8>> {
        koamm_stylus_math::orbital_math::solve_swap_with_fee(
            xi, xj, sumX, sumX2, dGross, n, rInt, kBound, wBound, f0, f1, f2,
        )
        .map_err(|e| format_error("solveSwapWithFee", e))
    }
}

fn format_error(scope: &str, err: koamm_stylus_math::MathError) -> Vec<u8> {
    alloc::format!("{scope}:{err:?}").into_bytes()
}
