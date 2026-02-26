#![cfg_attr(not(any(test, feature = "export-abi")), no_main)]
#![cfg_attr(not(any(test, feature = "export-abi")), no_std)]

#[macro_use]
extern crate alloc;

use alloc::vec::Vec;

use stylus_sdk::alloy_primitives::U256;
use stylus_sdk::prelude::*;

#[entrypoint]
#[storage]
pub struct TickEngineStylus {}

#[allow(non_snake_case)]
#[public]
impl TickEngineStylus {
    pub fn detectCrossing(
        &self,
        alphaCurrentNorm: U256,
        kIntMinNorm: U256,
        kBoundMaxNorm: U256,
        xi: U256,
        xj: U256,
        dNet: U256,
        rInt: U256,
        n: u16,
    ) -> Result<(bool, U256, U256, bool), Vec<u8>> {
        koamm_stylus_math::tick_engine::detect_crossing(
            alphaCurrentNorm,
            kIntMinNorm,
            kBoundMaxNorm,
            xi,
            xj,
            dNet,
            rInt,
            n,
        )
        .map_err(|e| format_error("detectCrossing", e))
    }

    pub fn computePartialToCrossing(
        &self,
        alphaCurrentNorm: U256,
        alphaCrossNorm: U256,
        xi: U256,
        xj: U256,
        rInt: U256,
        n: u16,
        dMax: U256,
    ) -> Result<U256, Vec<u8>> {
        koamm_stylus_math::tick_engine::compute_partial_to_crossing(
            alphaCurrentNorm,
            alphaCrossNorm,
            xi,
            xj,
            rInt,
            n,
            dMax,
        )
        .map_err(|e| format_error("computePartialToCrossing", e))
    }

    pub fn boundaryOrthogonalRadius(&self, rt: U256, kt: U256, n: u16) -> Result<U256, Vec<u8>> {
        koamm_stylus_math::tick_engine::boundary_orthogonal_radius(rt, kt, n)
            .map_err(|e| format_error("boundaryOrthogonalRadius", e))
    }
}

fn format_error(scope: &str, err: koamm_stylus_math::MathError) -> Vec<u8> {
    alloc::format!("{scope}:{err:?}").into_bytes()
}
