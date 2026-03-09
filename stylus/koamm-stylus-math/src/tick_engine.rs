use alloy_primitives::{I256, U256};

use crate::{wad_math, MathError, WAD};

pub fn detect_crossing(
    alpha_current_norm: U256,
    k_int_min_norm: U256,
    k_bound_max_norm: U256,
    xi: U256,
    xj: U256,
    d_net: U256,
    r_int: U256,
    n: u16,
) -> Result<(bool, U256, U256, bool), MathError> {
    if n < 2 {
        return Err(MathError::InvalidDimension);
    }

    let price_est = price_estimate(xi, xj, d_net, r_int)?;
    let amount_out_est = wad_math::mul_wad(d_net, price_est)?;

    let s_delta = if d_net > amount_out_est {
        d_net
            .checked_sub(amount_out_est)
            .ok_or(MathError::Overflow)?
    } else {
        U256::ZERO
    };

    let inv_sqrt_n = wad_math::div_wad(WAD, sqrt_n(n)?)?;
    let alpha_post_est = alpha_current_norm
        .checked_add(wad_math::mul_wad(s_delta, inv_sqrt_n)?)
        .ok_or(MathError::Overflow)?;

    if alpha_post_est < k_bound_max_norm {
        let alpha_cross_norm = k_bound_max_norm;
        let d_partial = compute_partial_to_crossing(
            alpha_current_norm,
            alpha_cross_norm,
            xi,
            xj,
            r_int,
            n,
            d_net,
        )?;
        return Ok((true, d_partial, alpha_cross_norm, false));
    }

    if alpha_post_est > k_int_min_norm {
        let alpha_cross_norm = k_int_min_norm;
        let d_partial = compute_partial_to_crossing(
            alpha_current_norm,
            alpha_cross_norm,
            xi,
            xj,
            r_int,
            n,
            d_net,
        )?;
        return Ok((true, d_partial, alpha_cross_norm, true));
    }

    Ok((false, U256::ZERO, U256::ZERO, false))
}

pub fn compute_partial_to_crossing(
    alpha_current_norm: U256,
    alpha_cross_norm: U256,
    xi: U256,
    xj: U256,
    r_int: U256,
    n: u16,
    d_max: U256,
) -> Result<U256, MathError> {
    if n < 2 {
        return Err(MathError::InvalidDimension);
    }

    let delta_alpha = if alpha_cross_norm > alpha_current_norm {
        alpha_cross_norm
            .checked_sub(alpha_current_norm)
            .ok_or(MathError::Overflow)?
    } else {
        alpha_current_norm
            .checked_sub(alpha_cross_norm)
            .ok_or(MathError::Overflow)?
    };

    let sqrt_n = sqrt_n(n)?;
    let p = price_estimate(xi, xj, U256::ZERO, r_int)?;

    let denom_signed = I256::from_raw(WAD)
        .checked_sub(I256::from_raw(p))
        .ok_or(MathError::Overflow)?;
    let denom_abs = wad_math::abs_i256(denom_signed);
    if denom_abs.is_zero() {
        return Ok(d_max);
    }

    let numerator = wad_math::mul_wad(delta_alpha, sqrt_n)?;
    let mut d_partial = wad_math::div_wad(numerator, denom_abs)?;
    if d_partial > d_max {
        d_partial = d_max;
    }

    Ok(d_partial)
}

pub fn boundary_orthogonal_radius(rt: U256, kt: U256, n: u16) -> Result<U256, MathError> {
    if n < 2 {
        return Err(MathError::InvalidDimension);
    }

    let sqrt_n = sqrt_n(n)?;
    let center = wad_math::mul_wad(rt, sqrt_n)?;
    let delta = if kt > center {
        kt.checked_sub(center).ok_or(MathError::Overflow)?
    } else {
        center.checked_sub(kt).ok_or(MathError::Overflow)?
    };

    let rt_sq = rt.checked_mul(rt).ok_or(MathError::Overflow)?;
    let delta_sq = delta.checked_mul(delta).ok_or(MathError::Overflow)?;

    if rt_sq <= delta_sq {
        return Ok(U256::ZERO);
    }

    Ok(wad_math::sqrt(
        rt_sq.checked_sub(delta_sq).ok_or(MathError::Overflow)?,
    ))
}

fn price_estimate(xi: U256, xj: U256, d_net: U256, r_int: U256) -> Result<U256, MathError> {
    let xi_new = xi.checked_add(d_net).ok_or(MathError::Overflow)?;
    if r_int <= xi_new || r_int <= xj {
        return Ok(WAD);
    }

    wad_math::div_wad(
        r_int.checked_sub(xi_new).ok_or(MathError::Overflow)?,
        r_int.checked_sub(xj).ok_or(MathError::Overflow)?,
    )
}

fn sqrt_n(n: u16) -> Result<U256, MathError> {
    let n_wad = U256::from(n)
        .checked_mul(WAD)
        .ok_or(MathError::Overflow)?
        .checked_mul(WAD)
        .ok_or(MathError::Overflow)?;
    Ok(wad_math::sqrt(n_wad))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn boundary_radius_non_negative() {
        let r = boundary_orthogonal_radius(
            U256::from(2_000_000u64) * WAD,
            U256::from(1_500_000u64) * WAD,
            3,
        )
        .expect("radius");
        assert!(r <= U256::from(2_000_000u64) * WAD);
    }

    #[test]
    fn crossing_partial_capped() {
        let d_max = U256::from(1_000u64) * WAD;
        let out = compute_partial_to_crossing(
            U256::from(100u64) * WAD,
            U256::from(50u64) * WAD,
            U256::from(1_000_000u64) * WAD,
            U256::from(1_000_000u64) * WAD,
            U256::from(2_000_000u64) * WAD,
            3,
            d_max,
        )
        .expect("partial");
        assert!(out <= d_max);
    }
}
