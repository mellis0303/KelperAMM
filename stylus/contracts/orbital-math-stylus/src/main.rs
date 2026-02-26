#![cfg_attr(not(feature = "export-abi"), allow(dead_code))]

fn main() {
    #[cfg(feature = "export-abi")]
    orbital_math_stylus::print_abi("MIT", "pragma solidity ^0.8.24;");
}
