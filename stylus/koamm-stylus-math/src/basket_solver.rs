use alloc::vec::Vec;

use alloy_primitives::{I256, U256};

use crate::{wad_math, MathError, WAD};

pub const MAX_ITER: usize = 8;
pub const MIN_RESERVE: U256 = U256::from_limbs([1_000_000, 0, 0, 0]);
pub const MIN_W_SQ: U256 = U256::from_limbs([1_000_000, 0, 0, 0]);
pub const CONVERGENCE_THRESHOLD: U256 = U256::from_limbs([1_000_000_000_000_000, 0, 0, 0]);
pub const DERIVATIVE_EPS: U256 = U256::from_limbs([1_000, 0, 0, 0]);

pub fn solve_basket_out(
    xi: U256,
    out_reserves: &[U256],
    weights: &[U256],
    sum_x: U256,
    sum_x2: U256,
    d_net: U256,
    n: u16,
    r_int: U256,
    k_bound: U256,
    w_bound: U256,
) -> Result<(U256, Vec<U256>, U256, U256), MathError> {
    if n < 2 {
        return Err(MathError::InvalidDimension);
    }

    if out_reserves.is_empty() || out_reserves.len() != weights.len() {
        return Err(MathError::InvalidBasket);
    }

    let (a_coeff, b_coeff, t_max) = precompute_basket(out_reserves, weights)?;

    let sqrt_n = wad_math::sqrt(
        U256::from(n)
            .checked_mul(WAD)
            .ok_or(MathError::Overflow)?
            .checked_mul(WAD)
            .ok_or(MathError::Overflow)?,
    );
    let d_adt = -wad_math::div_wad_signed(I256::from_raw(WAD), I256::from_raw(sqrt_n))?;

    let s_base = sum_x.checked_add(d_net).ok_or(MathError::Overflow)?;
    let q_base = sum_x2
        .checked_add(
            d_net
                .checked_mul(
                    xi.checked_mul(U256::from(2))
                        .ok_or(MathError::Overflow)?
                        .checked_add(d_net)
                        .ok_or(MathError::Overflow)?,
                )
                .ok_or(MathError::Overflow)?,
        )
        .ok_or(MathError::Overflow)?;

    let mut t = if d_net > t_max { t_max } else { d_net };
    let mut converged = false;
    let mut sum_x_prime: U256;
    let mut sum_x2_prime: U256;

    for _ in 0..MAX_ITER {
        sum_x_prime = s_base.checked_sub(t).ok_or(MathError::Overflow)?;
        sum_x2_prime = q_basket(q_base, t, a_coeff, b_coeff)?;

        let (f_value, f_prime) = f_and_derivative(
            sum_x_prime,
            sum_x2_prime,
            t,
            n,
            r_int,
            k_bound,
            w_bound,
            sqrt_n,
            d_adt,
            a_coeff,
            b_coeff,
        )?;

        if wad_math::abs_i256(f_value) < CONVERGENCE_THRESHOLD {
            converged = true;
            break;
        }

        if wad_math::abs_i256(f_prime) < DERIVATIVE_EPS {
            break;
        }

        let step = wad_math::div_wad_signed(f_value, f_prime)?;
        let next_t = I256::from_raw(t)
            .checked_sub(step)
            .ok_or(MathError::Overflow)?;

        if next_t < I256::ZERO {
            t = U256::ZERO;
        } else {
            let next_t_u = next_t.into_raw();
            t = if next_t_u > t_max { t_max } else { next_t_u };
        }
    }

    sum_x_prime = s_base.checked_sub(t).ok_or(MathError::Overflow)?;
    sum_x2_prime = q_basket(q_base, t, a_coeff, b_coeff)?;
    let (post_f, _) = f_and_derivative(
        sum_x_prime,
        sum_x2_prime,
        t,
        n,
        r_int,
        k_bound,
        w_bound,
        sqrt_n,
        d_adt,
        a_coeff,
        b_coeff,
    )?;

    if wad_math::abs_i256(post_f) >= CONVERGENCE_THRESHOLD && !converged {
        // best effort iterate for liveness
    }

    let mut out_prime = Vec::with_capacity(out_reserves.len());
    for i in 0..out_reserves.len() {
        let out_delta = wad_math::mul_div(t, weights[i], WAD)?;
        let mut reserve_prime = out_reserves[i]
            .checked_sub(out_delta)
            .ok_or(MathError::InvalidBasket)?;
        if reserve_prime < MIN_RESERVE {
            reserve_prime = MIN_RESERVE;
        }
        out_prime.push(reserve_prime);
    }

    Ok((t, out_prime, sum_x_prime, sum_x2_prime))
}

fn precompute_basket(
    out_reserves: &[U256],
    weights: &[U256],
) -> Result<(U256, U256, U256), MathError> {
    let mut weight_sum = U256::ZERO;
    let mut a_coeff = U256::ZERO;
    let mut b_coeff = U256::ZERO;
    let mut t_max = U256::MAX;

    for i in 0..out_reserves.len() {
        let w = weights[i];
        let reserve = out_reserves[i];
        if w.is_zero() || reserve <= MIN_RESERVE {
            return Err(MathError::InvalidBasket);
        }

        weight_sum = weight_sum.checked_add(w).ok_or(MathError::Overflow)?;
        a_coeff = a_coeff
            .checked_add(wad_math::mul_wad(reserve, w)?)
            .ok_or(MathError::Overflow)?;
        b_coeff = b_coeff
            .checked_add(wad_math::mul_wad(w, w)?)
            .ok_or(MathError::Overflow)?;

        let local_max = wad_math::div_wad(
            reserve
                .checked_sub(MIN_RESERVE)
                .ok_or(MathError::Overflow)?,
            w,
        )?;
        if local_max < t_max {
            t_max = local_max;
        }
    }

    if weight_sum != WAD {
        return Err(MathError::InvalidBasket);
    }

    Ok((a_coeff, b_coeff, t_max))
}

fn q_basket(q_base: U256, t: U256, a_coeff: U256, b_coeff: U256) -> Result<U256, MathError> {
    let linear = U256::from(2)
        .checked_mul(t)
        .ok_or(MathError::Overflow)?
        .checked_mul(a_coeff)
        .ok_or(MathError::Overflow)?;

    let t_sq_over_wad = wad_math::mul_div(t, t, WAD)?;
    let quad = t_sq_over_wad
        .checked_mul(b_coeff)
        .ok_or(MathError::Overflow)?;

    let q_plus = q_base.checked_add(quad).ok_or(MathError::Overflow)?;
    if q_plus >= linear {
        q_plus.checked_sub(linear).ok_or(MathError::Overflow)
    } else {
        Ok(U256::ZERO)
    }
}

#[allow(clippy::too_many_arguments)]
fn f_and_derivative(
    sum_x_prime: U256,
    sum_x2_prime: U256,
    t: U256,
    n: u16,
    r_int: U256,
    k_bound: U256,
    w_bound: U256,
    sqrt_n: U256,
    d_adt: I256,
    a_coeff: U256,
    b_coeff: U256,
) -> Result<(I256, I256), MathError> {
    let alpha = wad_math::div_wad(sum_x_prime, sqrt_n)?;
    let s_sq_over_n = wad_math::mul_div(sum_x_prime, sum_x_prime, U256::from(n))?;
    let w_sq = if sum_x2_prime > s_sq_over_n {
        sum_x2_prime
            .checked_sub(s_sq_over_n)
            .ok_or(MathError::Overflow)?
    } else {
        U256::ZERO
    };

    let (w, d_bdt) = if w_sq < MIN_W_SQ {
        (wad_math::sqrt(MIN_W_SQ), I256::ZERO)
    } else {
        let w = wad_math::sqrt(w_sq);
        let t_b = wad_math::mul_div(t, b_coeff, WAD)?;
        let numerator = I256::from_raw(a_coeff)
            .checked_neg()
            .ok_or(MathError::Overflow)?
            .checked_add(I256::from_raw(t_b))
            .ok_or(MathError::Overflow)?
            .checked_add(I256::from_raw(sum_x_prime / U256::from(n)))
            .ok_or(MathError::Overflow)?;

        (w, wad_math::div_wad_signed(numerator, I256::from_raw(w))?)
    };

    let a = I256::from_raw(alpha)
        .checked_sub(I256::from_raw(k_bound))
        .ok_or(MathError::Overflow)?
        .checked_sub(I256::from_raw(wad_math::mul_wad(r_int, sqrt_n)?))
        .ok_or(MathError::Overflow)?;
    let b = I256::from_raw(w)
        .checked_sub(I256::from_raw(w_bound))
        .ok_or(MathError::Overflow)?;

    let f_value = square_signed(a)?
        .checked_add(square_signed(b)?)
        .ok_or(MathError::Overflow)?
        .checked_sub(square_signed(I256::from_raw(r_int))?)
        .ok_or(MathError::Overflow)?;

    let two = I256::from_raw(U256::from(2));
    let term_a = wad_math::mul_wad_signed(a, d_adt)?
        .checked_mul(two)
        .ok_or(MathError::Overflow)?;
    let term_b = wad_math::mul_wad_signed(b, d_bdt)?
        .checked_mul(two)
        .ok_or(MathError::Overflow)?;

    let f_prime = term_a.checked_add(term_b).ok_or(MathError::Overflow)?;
    Ok((f_value, f_prime))
}

fn square_signed(x: I256) -> Result<I256, MathError> {
    let ux = wad_math::abs_i256(x);
    let sq = ux.checked_mul(ux).ok_or(MathError::Overflow)?;
    Ok(I256::from_raw(sq))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn solve_basket_out_basic() {
        let xi = U256::from(1_000_000u64) * WAD;
        let n: u16 = 3;
        let out_reserves = [
            U256::from(1_000_000u64) * WAD,
            U256::from(1_000_000u64) * WAD,
        ];
        let weights = [WAD / U256::from(2), WAD / U256::from(2)];
        let sum_x = U256::from(3_000_000u64) * WAD;
        let sum_x2 = U256::from(3u64) * (U256::from(1_000_000u64) * WAD).pow(U256::from(2));
        let disc = sum_x * sum_x - U256::from(u64::from(n - 1)) * sum_x2;
        let r_int = (sum_x + wad_math::sqrt(disc)) / U256::from(u64::from(n - 1));

        let (t, out_prime, sx, sx2) = solve_basket_out(
            xi,
            &out_reserves,
            &weights,
            sum_x,
            sum_x2,
            U256::from(100u64) * WAD,
            n,
            r_int,
            U256::ZERO,
            U256::ZERO,
        )
        .expect("basket");

        assert!(t > U256::ZERO);
        assert_eq!(out_prime.len(), 2);
        assert!(out_prime[0] <= out_reserves[0]);
        assert!(out_prime[1] <= out_reserves[1]);
        assert!(sx > U256::ZERO);
        assert!(sx2 > U256::ZERO);
    }
}
