#![cfg_attr(not(any(test, feature = "export-abi")), no_main)]
#![cfg_attr(not(any(test, feature = "export-abi")), no_std)]

#[macro_use]
extern crate alloc;

use alloc::vec::Vec;

use stylus_sdk::alloy_primitives::U256;
use stylus_sdk::prelude::*;

#[entrypoint]
#[storage]
pub struct BasketSolverStylus {}

#[allow(non_snake_case)]
#[public]
impl BasketSolverStylus {
    pub fn solveBasketOut(
        &self,
        xi: U256,
        outReserves: Vec<U256>,
        weights: Vec<U256>,
        sumX: U256,
        sumX2: U256,
        dNet: U256,
        n: u16,
        rInt: U256,
        kBound: U256,
        wBound: U256,
    ) -> Result<(U256, Vec<U256>, U256, U256), Vec<u8>> {
        koamm_stylus_math::basket_solver::solve_basket_out(
            xi,
            &outReserves,
            &weights,
            sumX,
            sumX2,
            dNet,
            n,
            rInt,
            kBound,
            wBound,
        )
        .map_err(|e| format_error("solveBasketOut", e))
    }
}

fn format_error(scope: &str, err: koamm_stylus_math::MathError) -> Vec<u8> {
    alloc::format!("{scope}:{err:?}").into_bytes()
}
