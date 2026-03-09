use alloy_primitives::{I256, U256, U512};

use crate::{MathError, WAD};

#[inline]
pub fn min(a: U256, b: U256) -> U256 {
    if a < b {
        a
    } else {
        b
    }
}

#[inline]
pub fn max(a: U256, b: U256) -> U256 {
    if a > b {
        a
    } else {
        b
    }
}

#[inline]
pub fn abs_i256(x: I256) -> U256 {
    if x < I256::ZERO {
        (-x).into_raw()
    } else {
        x.into_raw()
    }
}

pub fn mul_div(a: U256, b: U256, denominator: U256) -> Result<U256, MathError> {
    if denominator.is_zero() {
        return Err(MathError::DivisionByZero);
    }

    let num = U512::from(a)
        .checked_mul(U512::from(b))
        .ok_or(MathError::Overflow)?;
    let den = U512::from(denominator);
    let q = num / den;
    let limbs = q.into_limbs();
    if limbs[4] != 0 || limbs[5] != 0 || limbs[6] != 0 || limbs[7] != 0 {
        return Err(MathError::Overflow);
    }

    Ok(U256::from_limbs([limbs[0], limbs[1], limbs[2], limbs[3]]))
}

#[inline]
pub fn mul_wad(a: U256, b: U256) -> Result<U256, MathError> {
    mul_div(a, b, WAD)
}

#[inline]
pub fn div_wad(a: U256, b: U256) -> Result<U256, MathError> {
    mul_div(a, WAD, b)
}

pub fn mul_wad_signed(a: I256, b: I256) -> Result<I256, MathError> {
    let negative = (a < I256::ZERO) ^ (b < I256::ZERO);
    let ua = abs_i256(a);
    let ub = abs_i256(b);
    let unsigned = mul_div(ua, ub, WAD)?;
    let signed = I256::from_raw(unsigned);
    Ok(if negative { -signed } else { signed })
}

pub fn div_wad_signed(a: I256, b: I256) -> Result<I256, MathError> {
    if b == I256::ZERO {
        return Err(MathError::DivisionByZero);
    }

    let negative = (a < I256::ZERO) ^ (b < I256::ZERO);
    let ua = abs_i256(a);
    let ub = abs_i256(b);
    let unsigned = mul_div(ua, WAD, ub)?;
    let signed = I256::from_raw(unsigned);
    Ok(if negative { -signed } else { signed })
}

pub fn sqrt(x: U256) -> U256 {
    if x.is_zero() {
        return U256::ZERO;
    }

    let mut z = (x >> 1) + U256::from(1);
    let mut y = x;

    while z < y {
        y = z;
        z = ((x / z) + z) >> 1;
    }

    y
}
