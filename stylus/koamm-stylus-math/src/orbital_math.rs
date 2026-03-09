use alloy_primitives::{I256, U256};

use crate::{wad_math, MathError, WAD};

pub const MAX_ITER: usize = 8;
pub const MAX_BISECT_ITER: usize = 96;
pub const MIN_RESERVE: U256 = U256::from_limbs([1_000_000, 0, 0, 0]);
pub const MIN_W_SQ: U256 = U256::from_limbs([1_000_000, 0, 0, 0]);
pub const CONVERGENCE_THRESHOLD: U256 = U256::from_limbs([1_000_000_000_000_000, 0, 0, 0]);
pub const DERIVATIVE_EPS: U256 = U256::from_limbs([1_000, 0, 0, 0]);
pub const MAX_FEE: U256 = U256::from_limbs([500_000_000_000_000_000, 0, 0, 0]);

pub fn solve_swap(
    xi: U256,
    xj: U256,
    sum_x: U256,
    sum_x2: U256,
    d_net: U256,
    n: u16,
    r_int: U256,
    k_bound: U256,
    w_bound: U256,
) -> Result<(U256, U256, U256), MathError> {
    if n < 2 {
        return Err(MathError::InvalidDimension);
    }
    if xj <= MIN_RESERVE {
        return Err(MathError::InvalidInput);
    }

    let sqrt_n = sqrt_n(n)?;

    let xi_new = xi.checked_add(d_net).ok_or(MathError::Overflow)?;
    let s0 = sum_x.checked_add(d_net).ok_or(MathError::Overflow)?;

    let xi_sum = xi_new.checked_add(xi).ok_or(MathError::Overflow)?;
    let q_add = d_net.checked_mul(xi_sum).ok_or(MathError::Overflow)?;
    let q0 = sum_x2.checked_add(q_add).ok_or(MathError::Overflow)?;

    let initial_price = marginal_price_for_guess(xi_new, xj, r_int)?;
    let mut initial_out = wad_math::mul_wad(d_net, initial_price)?;
    let max_out = xj.checked_sub(MIN_RESERVE).ok_or(MathError::InvalidInput)?;
    if initial_out > max_out {
        initial_out = max_out;
    }

    let mut xj_prime = xj.checked_sub(initial_out).ok_or(MathError::Overflow)?;
    if xj_prime < MIN_RESERVE {
        xj_prime = MIN_RESERVE;
    }

    let mut sum_x_prime: U256;
    let mut sum_x2_prime: U256;
    for _ in 0..MAX_ITER {
        sum_x_prime = s0
            .checked_sub(xj)
            .ok_or(MathError::Overflow)?
            .checked_add(xj_prime)
            .ok_or(MathError::Overflow)?;
        sum_x2_prime = updated_q(q0, xj, xj_prime)?;

        let (f_value, f_prime, tolerance) = f_and_derivative(
            sum_x_prime,
            sum_x2_prime,
            xj_prime,
            n,
            r_int,
            k_bound,
            w_bound,
            sqrt_n,
        )?;

        if wad_math::abs_i256(f_value) <= tolerance {
            break;
        }

        if wad_math::abs_i256(f_prime) < DERIVATIVE_EPS {
            break;
        }

        let step = wad_math::div_wad_signed(f_value, f_prime)?;
        let next_x = I256::from_raw(xj_prime)
            .checked_sub(step)
            .ok_or(MathError::Overflow)?;

        if next_x < I256::from_raw(MIN_RESERVE) {
            xj_prime = MIN_RESERVE;
        } else if next_x > I256::from_raw(xj) {
            xj_prime = xj;
        } else {
            xj_prime = next_x.into_raw();
        }
    }

    sum_x_prime = s0
        .checked_sub(xj)
        .ok_or(MathError::Overflow)?
        .checked_add(xj_prime)
        .ok_or(MathError::Overflow)?;
    sum_x2_prime = updated_q(q0, xj, xj_prime)?;

    let (mut post_f, _, mut post_tolerance) = f_and_derivative(
        sum_x_prime,
        sum_x2_prime,
        xj_prime,
        n,
        r_int,
        k_bound,
        w_bound,
        sqrt_n,
    )?;

    if wad_math::abs_i256(post_f) > post_tolerance || xj_prime == xj {
        (xj_prime, sum_x_prime, sum_x2_prime) = fallback_solve_swap(
            q0,
            s0,
            xj,
            xj_prime,
            sum_x_prime,
            sum_x2_prime,
            post_f,
            n,
            r_int,
            k_bound,
            w_bound,
            sqrt_n,
            initial_out,
        )?;
    }

    (post_f, _, post_tolerance) = f_and_derivative(
        sum_x_prime,
        sum_x2_prime,
        xj_prime,
        n,
        r_int,
        k_bound,
        w_bound,
        sqrt_n,
    )?;
    if wad_math::abs_i256(post_f) > post_tolerance || (d_net != U256::ZERO && xj_prime >= xj) {
        return Err(MathError::InvariantNotSolved);
    }

    Ok((xj_prime, sum_x_prime, sum_x2_prime))
}

#[cfg(test)]
mod tests {
    use super::*;

    fn eq_setup() -> (U256, U256, U256, U256, u16, U256) {
        let xi = U256::from(1_000_000u64) * WAD;
        let xj = U256::from(1_000_000u64) * WAD;
        let n: u16 = 3;
        let sum_x = U256::from(3_000_000u64) * WAD;
        let sum_x2 = U256::from(3u64) * (U256::from(1_000_000u64) * WAD).pow(U256::from(2));
        let disc = sum_x * sum_x - U256::from(u64::from(n - 1)) * sum_x2;
        let r_int = (sum_x + wad_math::sqrt(disc)) / U256::from(u64::from(n - 1));
        (xi, xj, sum_x, sum_x2, n, r_int)
    }

    #[test]
    fn solve_swap_near_equilibrium() {
        let (xi, xj, sum_x, sum_x2, n, r_int) = eq_setup();
        let out = solve_swap(
            xi,
            xj,
            sum_x,
            sum_x2,
            U256::from(100u64) * WAD,
            n,
            r_int,
            U256::ZERO,
            U256::ZERO,
        )
        .expect("solve");

        assert!(out.0 < xj);
        assert!(out.0 > U256::ZERO);
        assert!(out.1 > U256::ZERO);
        assert!(out.2 > U256::ZERO);
    }

    #[test]
    fn compute_fee_directional() {
        let n: u16 = 3;
        let sum_x = U256::from(3_000_000u64) * WAD;
        let sum_x2 = U256::from(3u64) * (U256::from(1_000_000u64) * WAD).pow(U256::from(2));
        let sum_x_post = sum_x;
        let sum_x2_post = sum_x2 + U256::from(50_000u64) * WAD * WAD;

        let fee = compute_fee(
            sum_x,
            sum_x2,
            sum_x_post,
            sum_x2_post,
            n,
            U256::from(3_000_000_000_000_000u64),
            U256::from(50_000_000_000_000_000u64),
            U256::from(200_000_000_000_000_000u64),
        )
        .expect("fee");

        assert!(fee > U256::from(3_000_000_000_000_000u64));
        assert!(fee <= MAX_FEE);
    }
}

pub fn evaluate_invariant(
    sum_x: U256,
    sum_x2: U256,
    n: u16,
    r_int: U256,
    k_bound: U256,
    w_bound: U256,
) -> Result<(I256, U256), MathError> {
    if n < 2 {
        return Err(MathError::InvalidDimension);
    }

    let sqrt_n = sqrt_n(n)?;
    let alpha = wad_math::div_wad(sum_x, sqrt_n)?;
    let s_sq_over_n = wad_math::mul_div(sum_x, sum_x, U256::from(n))?;
    let w_sq = if sum_x2 > s_sq_over_n {
        sum_x2.checked_sub(s_sq_over_n).ok_or(MathError::Overflow)?
    } else {
        U256::ZERO
    };
    let w_norm = wad_math::sqrt(w_sq);

    let a = I256::from_raw(alpha)
        .checked_sub(I256::from_raw(k_bound))
        .ok_or(MathError::Overflow)?
        .checked_sub(I256::from_raw(wad_math::mul_wad(r_int, sqrt_n)?))
        .ok_or(MathError::Overflow)?;
    let b = I256::from_raw(w_norm)
        .checked_sub(I256::from_raw(w_bound))
        .ok_or(MathError::Overflow)?;

    let f_value = square_signed(a)?
        .checked_add(square_signed(b)?)
        .ok_or(MathError::Overflow)?
        .checked_sub(square_signed(I256::from_raw(r_int))?)
        .ok_or(MathError::Overflow)?;

    Ok((f_value, w_norm))
}

pub fn marginal_price(xi: U256, xj: U256, r_int: U256) -> Result<U256, MathError> {
    if r_int <= xi || r_int <= xj {
        return Err(MathError::InvalidInput);
    }

    wad_math::div_wad(
        r_int.checked_sub(xi).ok_or(MathError::Overflow)?,
        r_int.checked_sub(xj).ok_or(MathError::Overflow)?,
    )
}

pub fn compute_fee(
    sum_x: U256,
    sum_x2: U256,
    sum_x_post: U256,
    sum_x2_post: U256,
    n: u16,
    f0: U256,
    f1: U256,
    f2: U256,
) -> Result<U256, MathError> {
    if n < 2 {
        return Err(MathError::InvalidDimension);
    }

    let d_pre = dispersion(sum_x, sum_x2, n)?;
    let d_post = dispersion(sum_x_post, sum_x2_post, n)?;

    let directional = if d_post > d_pre {
        d_post.checked_sub(d_pre).ok_or(MathError::Overflow)?
    } else {
        U256::ZERO
    };

    let fee_raw = f0
        .checked_add(wad_math::mul_wad(f1, d_pre)?)
        .ok_or(MathError::Overflow)?
        .checked_add(wad_math::mul_wad(f2, directional)?)
        .ok_or(MathError::Overflow)?;

    Ok(if fee_raw > MAX_FEE { MAX_FEE } else { fee_raw })
}

pub fn solve_swap_with_fee(
    xi: U256,
    xj: U256,
    sum_x: U256,
    sum_x2: U256,
    d_gross: U256,
    n: u16,
    r_int: U256,
    k_bound: U256,
    w_bound: U256,
    f0: U256,
    f1: U256,
    f2: U256,
) -> Result<(U256, U256, U256, U256), MathError> {
    let one_minus_f0 = WAD.checked_sub(f0).ok_or(MathError::Overflow)?;
    let d_net_est = wad_math::mul_wad(d_gross, one_minus_f0)?;
    let (_, sx_est, sx2_est) =
        solve_swap(xi, xj, sum_x, sum_x2, d_net_est, n, r_int, k_bound, w_bound)?;

    let fee = compute_fee(sum_x, sum_x2, sx_est, sx2_est, n, f0, f1, f2)?;

    let one_minus_fee = WAD.checked_sub(fee).ok_or(MathError::Overflow)?;
    let d_net = wad_math::mul_wad(d_gross, one_minus_fee)?;
    let (xj_prime, sum_x_prime, sum_x2_prime) =
        solve_swap(xi, xj, sum_x, sum_x2, d_net, n, r_int, k_bound, w_bound)?;

    Ok((xj_prime, sum_x_prime, sum_x2_prime, fee))
}

fn f_and_derivative(
    sum_x_prime: U256,
    sum_x2_prime: U256,
    xj_prime: U256,
    n: u16,
    r_int: U256,
    k_bound: U256,
    w_bound: U256,
    sqrt_n: U256,
) -> Result<(I256, I256, U256), MathError> {
    let alpha = wad_math::div_wad(sum_x_prime, sqrt_n)?;
    let s_sq_over_n = wad_math::mul_div(sum_x_prime, sum_x_prime, U256::from(n))?;
    let w_sq = if sum_x2_prime > s_sq_over_n {
        sum_x2_prime
            .checked_sub(s_sq_over_n)
            .ok_or(MathError::Overflow)?
    } else {
        U256::ZERO
    };

    let (w, d_bdxj) = if w_sq < MIN_W_SQ {
        (wad_math::sqrt(MIN_W_SQ), I256::ZERO)
    } else {
        let w = wad_math::sqrt(w_sq);
        let mu = sum_x_prime / U256::from(n);
        let num = I256::from_raw(xj_prime)
            .checked_sub(I256::from_raw(mu))
            .ok_or(MathError::Overflow)?;
        (w, wad_math::div_wad_signed(num, I256::from_raw(w))?)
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

    let d_adxj = wad_math::div_wad_signed(I256::from_raw(WAD), I256::from_raw(sqrt_n))?;

    let two = I256::from_raw(U256::from(2));
    let term_a = wad_math::mul_wad_signed(a, d_adxj)?
        .checked_mul(two)
        .ok_or(MathError::Overflow)?;
    let term_b = wad_math::mul_wad_signed(b, d_bdxj)?
        .checked_mul(two)
        .ok_or(MathError::Overflow)?;

    let f_prime = term_a.checked_add(term_b).ok_or(MathError::Overflow)?;
    let tolerance = solver_tolerance(a, b, r_int)?;
    Ok((f_value, f_prime, tolerance))
}

fn fallback_solve_swap(
    q0: U256,
    s0: U256,
    xj: U256,
    current_xj_prime: U256,
    current_sum_x_prime: U256,
    current_sum_x2_prime: U256,
    current_f_value: I256,
    n: u16,
    r_int: U256,
    k_bound: U256,
    w_bound: U256,
    sqrt_n: U256,
    initial_out: U256,
) -> Result<(U256, U256, U256), MathError> {
    let mut best_xj_prime = current_xj_prime;
    let mut best_sum_x_prime = current_sum_x_prime;
    let mut best_sum_x2_prime = current_sum_x2_prime;
    let mut best_abs_f = wad_math::abs_i256(current_f_value);

    let max_out = xj.checked_sub(MIN_RESERVE).ok_or(MathError::InvalidInput)?;
    if max_out == U256::ZERO {
        return Ok((best_xj_prime, best_sum_x_prime, best_sum_x2_prime));
    }

    let mut probe_out = if initial_out == U256::ZERO {
        max_out / U256::from(16u64)
    } else {
        initial_out
    };
    if probe_out == U256::ZERO {
        probe_out = U256::from(1u64);
    }

    let mut high_x = xj;
    let (high_s, high_q) = candidate_state(q0, s0, xj, high_x)?;
    let (mut high_f, _, _) =
        f_and_derivative(high_s, high_q, high_x, n, r_int, k_bound, w_bound, sqrt_n)?;

    for _ in 0..8 {
        if probe_out > max_out {
            probe_out = max_out;
        }

        let low_x = xj.checked_sub(probe_out).ok_or(MathError::Overflow)?;
        let (low_s, low_q) = candidate_state(q0, s0, xj, low_x)?;
        let (low_f, _, _) =
            f_and_derivative(low_s, low_q, low_x, n, r_int, k_bound, w_bound, sqrt_n)?;
        let low_abs_f = wad_math::abs_i256(low_f);
        if low_abs_f < best_abs_f {
            best_abs_f = low_abs_f;
            best_xj_prime = low_x;
            best_sum_x_prime = low_s;
            best_sum_x2_prime = low_q;
        }

        if different_signs(low_f, high_f) {
            return bisect_swap_root(
                q0, s0, xj, low_x, high_x, low_f, high_f, n, r_int, k_bound, w_bound, sqrt_n,
            );
        }

        if probe_out == max_out {
            break;
        }

        high_x = low_x;
        high_f = low_f;
        probe_out = probe_out
            .checked_mul(U256::from(2u64))
            .ok_or(MathError::Overflow)?;
    }

    Ok((best_xj_prime, best_sum_x_prime, best_sum_x2_prime))
}

#[allow(clippy::too_many_arguments)]
fn bisect_swap_root(
    q0: U256,
    s0: U256,
    xj: U256,
    mut low_x: U256,
    mut high_x: U256,
    mut low_f: I256,
    _high_f: I256,
    n: u16,
    r_int: U256,
    k_bound: U256,
    w_bound: U256,
    sqrt_n: U256,
) -> Result<(U256, U256, U256), MathError> {
    let mut best_abs_f = U256::MAX;
    let mut best_xj_prime = low_x;
    let mut best_sum_x_prime = U256::ZERO;
    let mut best_sum_x2_prime = U256::ZERO;

    for _ in 0..MAX_BISECT_ITER {
        let mid_x = (low_x + high_x) >> 1;
        let (mid_s, mid_q) = candidate_state(q0, s0, xj, mid_x)?;
        let (mid_f, _, mid_tolerance) =
            f_and_derivative(mid_s, mid_q, mid_x, n, r_int, k_bound, w_bound, sqrt_n)?;
        let mid_abs_f = wad_math::abs_i256(mid_f);
        if mid_abs_f < best_abs_f {
            best_abs_f = mid_abs_f;
            best_xj_prime = mid_x;
            best_sum_x_prime = mid_s;
            best_sum_x2_prime = mid_q;
        }

        if mid_abs_f <= mid_tolerance || low_x + U256::from(1u64) >= high_x {
            break;
        }

        if different_signs(low_f, mid_f) {
            high_x = mid_x;
        } else {
            low_x = mid_x;
            low_f = mid_f;
        }
    }

    Ok((best_xj_prime, best_sum_x_prime, best_sum_x2_prime))
}

fn candidate_state(
    q0: U256,
    s0: U256,
    xj: U256,
    xj_prime: U256,
) -> Result<(U256, U256), MathError> {
    let sum_x_prime = s0
        .checked_sub(xj)
        .ok_or(MathError::Overflow)?
        .checked_add(xj_prime)
        .ok_or(MathError::Overflow)?;
    let sum_x2_prime = updated_q(q0, xj, xj_prime)?;
    Ok((sum_x_prime, sum_x2_prime))
}

fn different_signs(a: I256, b: I256) -> bool {
    (a < I256::ZERO && b > I256::ZERO) || (a > I256::ZERO && b < I256::ZERO)
}

fn updated_q(q0: U256, xj: U256, xj_prime: U256) -> Result<U256, MathError> {
    if xj_prime >= xj {
        let delta = xj_prime.checked_sub(xj).ok_or(MathError::Overflow)?;
        q0.checked_add(
            delta
                .checked_mul(xj_prime.checked_add(xj).ok_or(MathError::Overflow)?)
                .ok_or(MathError::Overflow)?,
        )
        .ok_or(MathError::Overflow)
    } else {
        let delta = xj.checked_sub(xj_prime).ok_or(MathError::Overflow)?;
        q0.checked_sub(
            delta
                .checked_mul(xj_prime.checked_add(xj).ok_or(MathError::Overflow)?)
                .ok_or(MathError::Overflow)?,
        )
        .ok_or(MathError::Overflow)
    }
}

fn sqrt_n(n: u16) -> Result<U256, MathError> {
    let n_wad = U256::from(n)
        .checked_mul(WAD)
        .ok_or(MathError::Overflow)?
        .checked_mul(WAD)
        .ok_or(MathError::Overflow)?;
    Ok(wad_math::sqrt(n_wad))
}

fn dispersion(sum_x: U256, sum_x2: U256, n: u16) -> Result<U256, MathError> {
    let s_sq_over_n = wad_math::mul_div(sum_x, sum_x, U256::from(n))?;
    let w_sq = if sum_x2 > s_sq_over_n {
        sum_x2.checked_sub(s_sq_over_n).ok_or(MathError::Overflow)?
    } else {
        U256::ZERO
    };

    let w = wad_math::sqrt(w_sq);
    wad_math::div_wad(w, sum_x.checked_add(WAD).ok_or(MathError::Overflow)?)
}

fn marginal_price_for_guess(xi_new: U256, xj: U256, r_int: U256) -> Result<U256, MathError> {
    if r_int <= xi_new || r_int <= xj {
        return Ok(WAD);
    }

    wad_math::div_wad(
        r_int.checked_sub(xi_new).ok_or(MathError::Overflow)?,
        r_int.checked_sub(xj).ok_or(MathError::Overflow)?,
    )
}

fn square_signed(x: I256) -> Result<I256, MathError> {
    let ux = wad_math::abs_i256(x);
    let sq = ux.checked_mul(ux).ok_or(MathError::Overflow)?;
    Ok(I256::from_raw(sq))
}

fn solver_tolerance(a: I256, b: I256, r_int: U256) -> Result<U256, MathError> {
    let base = wad_math::abs_i256(a)
        .checked_add(wad_math::abs_i256(b))
        .ok_or(MathError::Overflow)?
        .checked_add(r_int)
        .ok_or(MathError::Overflow)?;
    let mut tolerance = base
        .checked_mul(U256::from(2u64))
        .ok_or(MathError::Overflow)?
        .checked_add(U256::from(1u64))
        .ok_or(MathError::Overflow)?;
    if tolerance < CONVERGENCE_THRESHOLD {
        tolerance = CONVERGENCE_THRESHOLD;
    }
    Ok(tolerance)
}
