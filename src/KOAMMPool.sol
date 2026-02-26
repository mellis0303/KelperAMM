// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {IKOAMMPool} from "./interfaces/IKOAMMPool.sol";
import {IOrbitalMath} from "./interfaces/IOrbitalMath.sol";
import {ITickEngine} from "./interfaces/ITickEngine.sol";
import {IBasketSolver} from "./interfaces/IBasketSolver.sol";
import {IInsuranceVault} from "./interfaces/IInsuranceVault.sol";
import {IKOAMMFlashCallback} from "./interfaces/IKOAMMFlashCallback.sol";
import {IERC20Minimal} from "./interfaces/IERC20Minimal.sol";
import {ReentrancyGuard} from "./base/ReentrancyGuard.sol";
import {Ownable2Step} from "./base/Ownable2Step.sol";
import {ERC6909} from "./base/ERC6909.sol";
import {SafeTransferLib} from "./libraries/SafeTransferLib.sol";
import {WadMath} from "./libraries/WadMath.sol";

/// @title KOAMMPool
/// @notice Production-oriented KOAMM implementation supporting single-sphere and multi-tick orbital modes.
contract KOAMMPool is IKOAMMPool, ReentrancyGuard, Ownable2Step, ERC6909 {
    using SafeTransferLib for IERC20Minimal;
    using WadMath for uint256;

    uint256 public constant WAD = 1e18;
    uint256 public constant LP_TOKEN_ID = 0;
    uint256 public constant MINIMUM_LIQUIDITY = 1_000;
    uint256 public constant MIN_RESERVE = 1e6;
    uint256 public constant MAX_FEE = 5e17;
    uint16 public constant MAX_ORBIT_TICKS = 64;
    uint16 public constant MAX_SEGMENTS_PER_SWAP = 64;
    uint256 public constant X128 = 1 << 128;

    uint8 public constant QUARANTINE_NONE = 0;
    uint8 public constant QUARANTINE_WARNING = 1;
    uint8 public constant QUARANTINE_FULL = 2;

    uint16 public constant OBS_CAPACITY = 256;
    uint16 public constant MIN_OBSERVATIONS = 100;
    uint40 public constant MIN_TWAP_WINDOW = 30 minutes;

    struct Observation {
        uint40 timestamp;
        uint216 deviation;
    }

    struct PairSolve {
        uint256 xjPrime;
        uint256 sxPrime;
        uint256 sx2Prime;
        uint256 outWad;
        uint256 feeRate;
        uint256 dNet;
        uint256 rIntPrime;
        uint256 kBoundPrime;
        uint256 wBoundPrime;
        int24 kIntMinTickPrime;
        int24 kBoundMaxTickPrime;
    }

    struct OrbitTick {
        uint256 rt;
        uint256 kNorm;
        uint256 kAbs;
        uint256 wBoundary;
        bool boundary;
    }

    struct TickCache {
        uint256[] rt;
        uint256[] kNorm;
        uint256[] kAbs;
        uint256[] wBoundary;
        bool[] boundary;
    }

    error Expired();
    error InvalidToken();
    error InvalidArray();
    error InvalidBps();
    error InvalidN();
    error InvalidFee();
    error InvalidState();
    error QuarantinedToken();
    error Slippage();
    error ZeroOutput();
    error CapExceeded();
    error ReserveFloorViolation();
    error MaxAmountInExceeded();
    error FlashRepaymentInsufficient();
    error TickConfigInvalid();
    error TickCrossingFailed();
    error NoInteriorTick();
    error SegmentLimit();
    error ManualConsolidationDisabled();

    event Swap(
        address indexed sender,
        address indexed tokenIn,
        address indexed tokenOut,
        uint256 amountIn,
        uint256 amountOut,
        uint256 feeAmount,
        address to
    );
    event BasketSwap(
        address indexed sender,
        address indexed tokenIn,
        uint256 amountIn,
        uint256 feeAmount,
        address indexed to,
        address[] tokenOut,
        uint256[] amountOut
    );
    event FlashSwap(
        address indexed sender,
        address indexed tokenIn,
        address indexed tokenOut,
        uint256 amountIn,
        uint256 amountOut,
        address callback
    );
    event LiquidityAdded(address indexed provider, address indexed to, uint256 shares);
    event LiquidityRemoved(address indexed provider, address indexed to, uint256 shares);
    event FeeParamsUpdated(uint256 f0, uint256 f1, uint256 f2);
    event CapUpdated(address indexed token, uint256 capWad);
    event ReserveFloorUpdated(address indexed token, uint256 floorWad);
    event QuarantineStateSet(address indexed token, uint8 state);
    event AutoQuarantine(address indexed token, uint8 state, uint256 averageDeviation);
    event ObservationRecorded(address indexed token, uint256 deviation, uint40 timestamp);
    event ConsolidationStateUpdated(
        uint256 rInt, uint256 kBound, uint256 wBound, int24 kIntMinTick, int24 kBoundMaxTick
    );
    event OrbitTicksConfigured(uint256 tickCount);
    event OrbitTickCrossed(uint256 indexed tickIndex, bool interiorToBoundary);
    event OrbitTickStateSet(
        uint256 indexed tickIndex, uint256 rt, uint256 kNorm, uint256 kAbs, uint256 wBoundary, bool boundary
    );
    event FeeGrowthPerTickUnitUpdated(uint256 feeGrowthPerTickUnitX128, uint256 feeAmountWad);

    uint16 public immutable n;

    IOrbitalMath public immutable orbitalMath;
    ITickEngine public immutable tickEngine;
    IBasketSolver public immutable basketSolver;
    IInsuranceVault public immutable insuranceVault;

    uint256 public immutable baseCapWad;
    uint256 public immutable betaWad;

    uint256 public sumX;
    uint256 public sumX2;

    // Consolidation state; v1 uses a single interior regime and keeps boundaries at zero.
    uint256 public rInt;
    uint256 public kBound;
    uint256 public wBound;
    int24 public kIntMinTick;
    int24 public kBoundMaxTick;

    uint256 public f0;
    uint256 public f1;
    uint256 public f2;

    uint256 public warningDeviation;
    uint256 public fullDeviation;
    uint256 public recoverDeviation;

    IERC20Minimal[] public tokenList;
    uint8[] public tokenDecimals;
    uint256[] public x;
    uint256[] public capWad;
    uint256[] public reserveFloorWad;
    uint256[] public accruedFeeWad;
    uint8[] public quarantineState;
    uint40[] public warningSince;

    uint16[] private _obsHead;
    uint16[] private _obsSize;
    uint256[] private _obsDeviationSum;

    mapping(address => uint16) private _indexPlusOne;
    mapping(uint16 => mapping(uint16 => Observation)) private _observations;

    bool public multiTickEnabled;
    uint256 public feeGrowthPerTickUnitX128;
    OrbitTick[] private _orbitTicks;
    uint256[] public tickFeeGrowthOutsideX128;

    // Reserved storage for future per-position concentrated-liquidity expansion.
    uint256[112] public reservedPerTickFeeGrowth;

    constructor(
        address owner_,
        address[] memory tokens_,
        address orbitalMath_,
        address tickEngine_,
        address basketSolver_,
        address insuranceVault_,
        uint256 initialRInt,
        uint256 initialKBound,
        uint256 initialWBound,
        uint256 baseCapWad_,
        uint256 betaWad_,
        uint256 f0_,
        uint256 f1_,
        uint256 f2_
    ) Ownable2Step(owner_) {
        uint256 tokenCount = tokens_.length;
        if (tokenCount < 2 || tokenCount > 8) revert InvalidN();
        if (baseCapWad_ == 0) revert InvalidState();
        if (f0_ > MAX_FEE || f1_ > MAX_FEE || f2_ > MAX_FEE) revert InvalidFee();

        n = uint16(tokenCount);
        orbitalMath = IOrbitalMath(orbitalMath_);
        tickEngine = ITickEngine(tickEngine_);
        basketSolver = IBasketSolver(basketSolver_);
        insuranceVault = IInsuranceVault(insuranceVault_);

        baseCapWad = baseCapWad_;
        betaWad = betaWad_;

        tokenList = new IERC20Minimal[](tokenCount);
        tokenDecimals = new uint8[](tokenCount);
        x = new uint256[](tokenCount);
        capWad = new uint256[](tokenCount);
        reserveFloorWad = new uint256[](tokenCount);
        accruedFeeWad = new uint256[](tokenCount);
        quarantineState = new uint8[](tokenCount);
        warningSince = new uint40[](tokenCount);
        _obsHead = new uint16[](tokenCount);
        _obsSize = new uint16[](tokenCount);
        _obsDeviationSum = new uint256[](tokenCount);

        address prev;
        for (uint256 i = 0; i < tokenCount; ++i) {
            address token = tokens_[i];
            if (token == address(0) || token <= prev || _indexPlusOne[token] != 0) revert InvalidToken();
            prev = token;

            IERC20Minimal erc20 = IERC20Minimal(token);
            tokenList[i] = erc20;
            _indexPlusOne[token] = uint16(i + 1);

            uint8 dec = erc20.decimals();
            if (dec > 24) revert InvalidToken();
            tokenDecimals[i] = dec;

            capWad[i] = baseCapWad_;
            reserveFloorWad[i] = MIN_RESERVE;
        }

        f0 = f0_;
        f1 = f1_;
        f2 = f2_;

        warningDeviation = 4e16;
        fullDeviation = 8e16;
        recoverDeviation = 2e16;

        rInt = initialRInt;
        kBound = initialKBound;
        wBound = initialWBound;

        emit FeeParamsUpdated(f0_, f1_, f2_);
        emit ConsolidationStateUpdated(initialRInt, initialKBound, initialWBound, 0, 0);
    }

    function getTokens() external view returns (address[] memory tokens) {
        uint256 len = tokenList.length;
        tokens = new address[](len);
        for (uint256 i = 0; i < len; ++i) {
            tokens[i] = address(tokenList[i]);
        }
    }

    function orbitTickCount() external view returns (uint256) {
        return _orbitTicks.length;
    }

    function getOrbitTick(uint256 tickIndex)
        external
        view
        returns (uint256 rt, uint256 kNorm, uint256 kAbs, uint256 wBoundary, bool boundary)
    {
        if (tickIndex >= _orbitTicks.length) revert TickConfigInvalid();
        OrbitTick storage tick = _orbitTicks[tickIndex];
        rt = tick.rt;
        kNorm = tick.kNorm;
        kAbs = tick.kAbs;
        wBoundary = tick.wBoundary;
        boundary = tick.boundary;
    }

    function addLiquidity(uint256[] calldata amounts, address to, uint256 minShares, uint256 deadline)
        external
        nonReentrant
        returns (uint256 shares)
    {
        if (block.timestamp > deadline) revert Expired();
        if (amounts.length != n) revert InvalidArray();

        uint256 supply = totalSupply(LP_TOKEN_ID);
        uint256 len = n;
        uint256[] memory inWad = new uint256[](len);
        uint256[] memory inNative = new uint256[](len);

        for (uint256 i = 0; i < len; ++i) {
            IERC20Minimal token = tokenList[i];
            uint256 beforeBal = token.balanceOf(address(this));
            token.safeTransferFrom(msg.sender, address(this), amounts[i]);
            uint256 afterBal = token.balanceOf(address(this));
            uint256 actualIn = afterBal - beforeBal;
            inNative[i] = actualIn;
            inWad[i] = WadMath.toWad(actualIn, tokenDecimals[i]);
            if (inWad[i] == 0) revert InvalidState();
        }

        if (supply == 0) {
            for (uint256 i = 0; i < len; ++i) {
                shares += inWad[i];
                x[i] += inWad[i];
            }
            if (shares <= MINIMUM_LIQUIDITY) revert InvalidState();
            _mint(address(0), LP_TOKEN_ID, MINIMUM_LIQUIDITY);
            shares -= MINIMUM_LIQUIDITY;
        } else {
            shares = type(uint256).max;
            for (uint256 i = 0; i < len; ++i) {
                if (x[i] == 0) revert InvalidState();
                uint256 candidate = WadMath.mulDiv(inWad[i], supply, x[i]);
                if (candidate < shares) shares = candidate;
            }
            if (shares == 0) revert InvalidState();

            for (uint256 i = 0; i < len; ++i) {
                uint256 usedWad = WadMath.mulDiv(x[i], shares, supply);
                uint256 usedNative = WadMath.fromWad(usedWad, tokenDecimals[i]);
                if (usedNative > inNative[i]) {
                    usedNative = inNative[i];
                    usedWad = WadMath.toWad(usedNative, tokenDecimals[i]);
                }

                x[i] += usedWad;
                uint256 refund = inNative[i] > usedNative ? inNative[i] - usedNative : 0;
                if (refund > 0) {
                    tokenList[i].safeTransfer(msg.sender, refund);
                }
            }
        }

        if (shares < minShares) revert Slippage();

        _mint(to, LP_TOKEN_ID, shares);
        _recomputeAggregates();
        if (!multiTickEnabled) {
            _recomputeRIntSingleTick();
        }
        _refreshAllCapsInternal();

        emit LiquidityAdded(msg.sender, to, shares);
    }

    function removeLiquidity(uint256 shares, address to, uint256[] calldata minAmountsOut, uint256 deadline)
        external
        nonReentrant
        returns (uint256[] memory amountsOut)
    {
        if (block.timestamp > deadline) revert Expired();
        if (minAmountsOut.length != n) revert InvalidArray();

        uint256 supply = totalSupply(LP_TOKEN_ID);
        if (shares == 0 || shares > balanceOf[LP_TOKEN_ID][msg.sender] || supply == 0) revert InvalidState();

        amountsOut = new uint256[](n);

        _burn(msg.sender, LP_TOKEN_ID, shares);

        for (uint256 i = 0; i < n; ++i) {
            uint256 reserveOutWad = WadMath.mulDiv(x[i], shares, supply);
            uint256 feeOutWad = WadMath.mulDiv(accruedFeeWad[i], shares, supply);

            x[i] -= reserveOutWad;
            accruedFeeWad[i] -= feeOutWad;

            uint256 amountNative = WadMath.fromWad(reserveOutWad + feeOutWad, tokenDecimals[i]);
            if (amountNative < minAmountsOut[i]) revert Slippage();

            amountsOut[i] = amountNative;
            tokenList[i].safeTransfer(to, amountNative);
        }

        _recomputeAggregates();
        if (!multiTickEnabled) {
            _recomputeRIntSingleTick();
        }
        _refreshAllCapsInternal();

        emit LiquidityRemoved(msg.sender, to, shares);
    }

    function swapExactIn(
        address tokenIn,
        address tokenOut,
        uint256 amountIn,
        uint256 amountOutMin,
        address to,
        uint256 deadline
    ) external nonReentrant returns (uint256 amountOut) {
        if (block.timestamp > deadline) revert Expired();

        uint16 i = _indexOf(tokenIn);
        uint16 j = _indexOf(tokenOut);
        if (i == j) revert InvalidToken();
        if (quarantineState[i] == QUARANTINE_FULL) revert QuarantinedToken();

        IERC20Minimal inToken = tokenList[i];
        uint256 beforeIn = inToken.balanceOf(address(this));
        inToken.safeTransferFrom(msg.sender, address(this), amountIn);
        uint256 afterIn = inToken.balanceOf(address(this));
        uint256 actualIn = afterIn - beforeIn;

        uint256 dGrossWad = _applyCapAndRefund(i, actualIn, msg.sender);
        (PairSolve memory solve, bool[] memory boundaryState) = _solvePair(i, j, dGrossWad);

        if (solve.outWad == 0) revert ZeroOutput();
        if (solve.xjPrime < reserveFloorWad[j]) revert ReserveFloorViolation();

        x[i] += solve.dNet;
        x[j] = solve.xjPrime;
        sumX = solve.sxPrime;
        sumX2 = solve.sx2Prime;
        uint256 feeAmountWad = dGrossWad - solve.dNet;
        accruedFeeWad[i] += feeAmountWad;
        if (multiTickEnabled) {
            _commitOrbitTickTransition(boundaryState, solve);
            _updateFeeGrowthPerTick(feeAmountWad, solve.rIntPrime);
        }

        amountOut = WadMath.fromWad(solve.outWad, tokenDecimals[j]);
        if (amountOut < amountOutMin) revert Slippage();

        tokenList[j].safeTransfer(to, amountOut);

        _recordObservation(i);
        _recordObservation(j);

        emit Swap(
            msg.sender,
            tokenIn,
            tokenOut,
            actualIn,
            amountOut,
            actualIn - WadMath.fromWad(solve.dNet, tokenDecimals[i]),
            to
        );
    }

    function swapExactInBasketOut(
        address tokenIn,
        address[] calldata tokensOut,
        uint256[] calldata bpsOut,
        uint256 amountIn,
        uint256[] calldata amountOutMin,
        address to,
        uint256 deadline
    ) external nonReentrant returns (uint256[] memory amountOut) {
        if (block.timestamp > deadline) revert Expired();
        if (tokensOut.length == 0 || tokensOut.length != bpsOut.length || tokensOut.length != amountOutMin.length) {
            revert InvalidArray();
        }

        uint16 i = _indexOf(tokenIn);
        if (quarantineState[i] == QUARANTINE_FULL) revert QuarantinedToken();

        uint256 m = tokensOut.length;
        uint16[] memory outIndex = new uint16[](m);
        uint256[] memory outReserves = new uint256[](m);
        uint256[] memory weights = new uint256[](m);

        uint256 bpsSum;
        for (uint256 k = 0; k < m; ++k) {
            uint16 idx = _indexOf(tokensOut[k]);
            if (idx == i) revert InvalidToken();
            outIndex[k] = idx;
            outReserves[k] = x[idx];

            uint256 bps = bpsOut[k];
            bpsSum += bps;
            weights[k] = bps * 1e14;
        }
        if (bpsSum != 10_000) revert InvalidBps();

        IERC20Minimal inToken = tokenList[i];
        uint256 beforeIn = inToken.balanceOf(address(this));
        inToken.safeTransferFrom(msg.sender, address(this), amountIn);
        uint256 actualIn = inToken.balanceOf(address(this)) - beforeIn;

        uint256 dGrossWad = _applyCapAndRefund(i, actualIn, msg.sender);

        uint256 dNetEst = dGrossWad.mulWad(WAD - f0);
        (,, uint256 sxEst, uint256 sx2Est) =
            basketSolver.solveBasketOut(x[i], outReserves, weights, sumX, sumX2, dNetEst, n, rInt, kBound, wBound);

        uint256 feeRate = orbitalMath.computeFee(sumX, sumX2, sxEst, sx2Est, n, f0, f1, f2);
        uint256 dNet = dGrossWad.mulWad(WAD - feeRate);

        (uint256 t, uint256[] memory outPrime, uint256 sxPrime, uint256 sx2Prime) =
            basketSolver.solveBasketOut(x[i], outReserves, weights, sumX, sumX2, dNet, n, rInt, kBound, wBound);

        if (t == 0) revert ZeroOutput();
        _ensureBasketNoCrossing(sxPrime);

        x[i] += dNet;
        accruedFeeWad[i] += dGrossWad - dNet;

        amountOut = new uint256[](m);
        for (uint256 k = 0; k < m; ++k) {
            uint16 idx = outIndex[k];
            uint256 outWad = outReserves[k] - outPrime[k];
            if (outPrime[k] < reserveFloorWad[idx]) revert ReserveFloorViolation();

            uint256 outNative = WadMath.fromWad(outWad, tokenDecimals[idx]);
            if (outNative < amountOutMin[k]) revert Slippage();

            x[idx] = outPrime[k];
            amountOut[k] = outNative;
            tokenList[idx].safeTransfer(to, outNative);

            _recordObservation(idx);
        }

        sumX = sxPrime;
        sumX2 = sx2Prime;

        _recordObservation(i);

        emit BasketSwap(
            msg.sender, tokenIn, actualIn, actualIn - WadMath.fromWad(dNet, tokenDecimals[i]), to, tokensOut, amountOut
        );
    }

    function flashSwap(
        address tokenIn,
        address tokenOut,
        uint256 amountOut,
        uint256 maxAmountIn,
        address callback,
        bytes calldata data
    ) external override nonReentrant returns (uint256 amountIn) {
        if (callback == address(0)) revert InvalidState();

        uint16 i = _indexOf(tokenIn);
        uint16 j = _indexOf(tokenOut);
        if (i == j) revert InvalidToken();
        if (quarantineState[i] == QUARANTINE_FULL) revert QuarantinedToken();

        uint256 outTargetWad = WadMath.toWad(amountOut, tokenDecimals[j]);
        uint256 maxInWad = WadMath.toWad(maxAmountIn, tokenDecimals[i]);

        uint256 requiredInWad = _quoteExactOutWad(i, j, outTargetWad, maxInWad);
        amountIn = WadMath.fromWad(requiredInWad, tokenDecimals[i]);
        if (amountIn > maxAmountIn) revert MaxAmountInExceeded();

        tokenList[j].safeTransfer(callback, amountOut);

        IERC20Minimal inToken = tokenList[i];
        uint256 beforeIn = inToken.balanceOf(address(this));
        IKOAMMFlashCallback(callback).koammFlashCallback(tokenIn, amountIn, 0, data);
        uint256 afterIn = inToken.balanceOf(address(this));
        uint256 repaid = afterIn - beforeIn;
        if (repaid < amountIn) revert FlashRepaymentInsufficient();

        uint256 refund = repaid - amountIn;
        if (refund > 0) {
            inToken.safeTransfer(callback, refund);
        }

        uint256 dGrossWad = _applyCapAndRefund(i, amountIn, callback);
        (PairSolve memory solve, bool[] memory boundaryState) = _solvePair(i, j, dGrossWad);

        uint256 paidOutWad = WadMath.toWad(amountOut, tokenDecimals[j]);
        if (solve.outWad < paidOutWad) revert Slippage();
        if (solve.xjPrime < reserveFloorWad[j]) revert ReserveFloorViolation();

        x[i] += solve.dNet;
        x[j] = solve.xjPrime;
        sumX = solve.sxPrime;
        sumX2 = solve.sx2Prime;
        uint256 feeAmountWad = dGrossWad - solve.dNet;
        accruedFeeWad[i] += feeAmountWad;
        if (solve.outWad > paidOutWad) {
            accruedFeeWad[j] += solve.outWad - paidOutWad;
        }
        if (multiTickEnabled) {
            _commitOrbitTickTransition(boundaryState, solve);
            _updateFeeGrowthPerTick(feeAmountWad, solve.rIntPrime);
        }

        _recordObservation(i);
        _recordObservation(j);

        emit FlashSwap(msg.sender, tokenIn, tokenOut, amountIn, amountOut, callback);
    }

    function quoteSwapExactIn(address tokenIn, address tokenOut, uint256 amountIn)
        external
        view
        override
        returns (uint256 amountOut, uint256 feeAmount)
    {
        uint16 i = _indexOf(tokenIn);
        uint16 j = _indexOf(tokenOut);
        if (i == j) revert InvalidToken();
        if (quarantineState[i] == QUARANTINE_FULL) revert QuarantinedToken();

        uint256 dGrossWad = WadMath.toWad(amountIn, tokenDecimals[i]);
        uint256 capRemaining = capWad[i] > x[i] ? capWad[i] - x[i] : 0;
        if (capRemaining == 0) revert CapExceeded();
        if (dGrossWad > capRemaining) dGrossWad = capRemaining;

        (PairSolve memory solve,) = _solvePair(i, j, dGrossWad);
        amountOut = WadMath.fromWad(solve.outWad, tokenDecimals[j]);
        feeAmount = WadMath.fromWad(dGrossWad - solve.dNet, tokenDecimals[i]);
    }

    function quoteBasketOut(address tokenIn, address[] calldata tokensOut, uint256[] calldata bpsOut, uint256 amountIn)
        external
        view
        override
        returns (uint256[] memory amountOut, uint256 feeAmount)
    {
        if (tokensOut.length == 0 || tokensOut.length != bpsOut.length) revert InvalidArray();

        uint16 i = _indexOf(tokenIn);
        if (quarantineState[i] == QUARANTINE_FULL) revert QuarantinedToken();

        uint256 m = tokensOut.length;
        uint16[] memory outIndex = new uint16[](m);
        uint256[] memory outReserves = new uint256[](m);
        uint256[] memory weights = new uint256[](m);

        uint256 bpsSum;
        for (uint256 k = 0; k < m; ++k) {
            uint16 idx = _indexOf(tokensOut[k]);
            if (idx == i) revert InvalidToken();
            outIndex[k] = idx;
            outReserves[k] = x[idx];

            uint256 bps = bpsOut[k];
            bpsSum += bps;
            weights[k] = bps * 1e14;
        }
        if (bpsSum != 10_000) revert InvalidBps();

        uint256 dGrossWad = WadMath.toWad(amountIn, tokenDecimals[i]);
        uint256 capRemaining = capWad[i] > x[i] ? capWad[i] - x[i] : 0;
        if (capRemaining == 0) revert CapExceeded();
        if (dGrossWad > capRemaining) dGrossWad = capRemaining;

        uint256 dNetEst = dGrossWad.mulWad(WAD - f0);
        (,, uint256 sxEst, uint256 sx2Est) =
            basketSolver.solveBasketOut(x[i], outReserves, weights, sumX, sumX2, dNetEst, n, rInt, kBound, wBound);

        uint256 feeRate = orbitalMath.computeFee(sumX, sumX2, sxEst, sx2Est, n, f0, f1, f2);
        uint256 dNet = dGrossWad.mulWad(WAD - feeRate);

        (, uint256[] memory outPrime, uint256 sxPrime,) =
            basketSolver.solveBasketOut(x[i], outReserves, weights, sumX, sumX2, dNet, n, rInt, kBound, wBound);
        _ensureBasketNoCrossing(sxPrime);

        amountOut = new uint256[](m);
        for (uint256 k = 0; k < m; ++k) {
            uint16 idx = outIndex[k];
            uint256 outWad = outReserves[k] - outPrime[k];
            amountOut[k] = WadMath.fromWad(outWad, tokenDecimals[idx]);
        }

        feeAmount = WadMath.fromWad(dGrossWad - dNet, tokenDecimals[i]);
    }

    function isQuarantined(address token) external view override returns (bool) {
        uint16 idx = _indexOf(token);
        return quarantineState[idx] == QUARANTINE_FULL;
    }

    function getCap(address token) external view override returns (uint256) {
        uint16 idx = _indexOf(token);
        return WadMath.fromWad(capWad[idx], tokenDecimals[idx]);
    }

    function getImpliedPrice(address tokenA, address tokenB) external view override returns (uint256) {
        uint16 i = _indexOf(tokenA);
        uint16 j = _indexOf(tokenB);
        if (i == j) revert InvalidToken();

        if (rInt > x[i] && rInt > x[j]) {
            return (rInt - x[i]).divWad(rInt - x[j]);
        }
        if (x[j] == 0) revert InvalidState();
        return x[i].divWad(x[j]);
    }

    function getConsolidationState() external view override returns (uint256, uint256, uint256, int24, int24) {
        return (rInt, kBound, wBound, kIntMinTick, kBoundMaxTick);
    }

    function setFeeParams(uint256 newF0, uint256 newF1, uint256 newF2) external onlyOwner {
        if (newF0 > MAX_FEE || newF1 > MAX_FEE || newF2 > MAX_FEE) revert InvalidFee();
        f0 = newF0;
        f1 = newF1;
        f2 = newF2;
        emit FeeParamsUpdated(newF0, newF1, newF2);
    }

    function setTokenCap(address token, uint256 capNative) external onlyOwner {
        uint16 idx = _indexOf(token);
        uint256 cap_ = WadMath.toWad(capNative, tokenDecimals[idx]);
        capWad[idx] = cap_;
        emit CapUpdated(token, cap_);
    }

    function setReserveFloor(address token, uint256 floorNative) external onlyOwner {
        uint16 idx = _indexOf(token);
        uint256 floorWad = WadMath.toWad(floorNative, tokenDecimals[idx]);
        if (floorWad < MIN_RESERVE) floorWad = MIN_RESERVE;
        reserveFloorWad[idx] = floorWad;
        emit ReserveFloorUpdated(token, floorWad);
    }

    function setQuarantineState(address token, uint8 state) external onlyOwner {
        if (state > QUARANTINE_FULL) revert InvalidState();
        uint16 idx = _indexOf(token);
        quarantineState[idx] = state;
        if (state == QUARANTINE_WARNING) {
            warningSince[idx] = uint40(block.timestamp);
        }
        emit QuarantineStateSet(token, state);
    }

    function setDeviationThresholds(uint256 warningDev, uint256 fullDev, uint256 recoverDev) external onlyOwner {
        if (!(recoverDev <= warningDev && warningDev <= fullDev)) revert InvalidState();
        warningDeviation = warningDev;
        fullDeviation = fullDev;
        recoverDeviation = recoverDev;
    }

    function configureOrbitTicks(uint256[] calldata rtList, uint256[] calldata kNormList, bool[] calldata boundaryList)
        external
        onlyOwner
    {
        uint256 len = rtList.length;
        if (len == 0 || len > MAX_ORBIT_TICKS || len != kNormList.length || len != boundaryList.length) {
            revert TickConfigInvalid();
        }

        delete _orbitTicks;
        delete tickFeeGrowthOutsideX128;

        bool hasInterior;
        uint256 prevKNorm;
        for (uint256 t = 0; t < len; ++t) {
            uint256 rt = rtList[t];
            uint256 kNorm = kNormList[t];
            if (rt == 0) revert TickConfigInvalid();
            if (t > 0 && kNorm <= prevKNorm) revert TickConfigInvalid();
            prevKNorm = kNorm;

            // k is represented in the same consolidated alpha-normalized units used at runtime.
            uint256 kAbs = kNorm;
            uint256 wBoundary = tickEngine.boundaryOrthogonalRadius(rt, kAbs, n);
            bool boundary = boundaryList[t];
            if (!boundary) hasInterior = true;

            _orbitTicks.push(OrbitTick({rt: rt, kNorm: kNorm, kAbs: kAbs, wBoundary: wBoundary, boundary: boundary}));
            tickFeeGrowthOutsideX128.push(0);

            emit OrbitTickStateSet(t, rt, kNorm, kAbs, wBoundary, boundary);
        }

        if (!hasInterior) revert NoInteriorTick();
        multiTickEnabled = true;
        _syncConsolidationFromTicks();
        emit OrbitTicksConfigured(len);
    }

    function disableOrbitTicks() external onlyOwner {
        delete _orbitTicks;
        delete tickFeeGrowthOutsideX128;
        multiTickEnabled = false;
        feeGrowthPerTickUnitX128 = 0;
        kBound = 0;
        wBound = 0;
        kIntMinTick = 0;
        kBoundMaxTick = 0;
        _recomputeRIntSingleTick();
        emit OrbitTicksConfigured(0);
    }

    function setConsolidationState(
        uint256 newRInt,
        uint256 newKBound,
        uint256 newWBound,
        int24 newKIntMinTick,
        int24 newKBoundMaxTick
    ) external onlyOwner {
        if (multiTickEnabled) revert ManualConsolidationDisabled();
        rInt = newRInt;
        kBound = newKBound;
        wBound = newWBound;
        kIntMinTick = newKIntMinTick;
        kBoundMaxTick = newKBoundMaxTick;

        emit ConsolidationStateUpdated(newRInt, newKBound, newWBound, newKIntMinTick, newKBoundMaxTick);
    }

    function refreshCap(address token) public {
        uint16 idx = _indexOf(token);
        uint256 bondNative = insuranceVault.bondOf(token);
        uint256 bondWad = WadMath.toWad(bondNative, tokenDecimals[idx]);

        uint256 byBond = baseCapWad + betaWad.mulWad(bondWad);
        uint256 cap_ = byBond;
        if (sumX != 0) {
            uint256 tvlBound = (sumX / n) + baseCapWad;
            if (tvlBound < cap_) cap_ = tvlBound;
        }

        capWad[idx] = cap_;
        emit CapUpdated(token, cap_);
    }

    function refreshAllCaps() external {
        _refreshAllCapsInternal();
    }

    function depositInsuranceBond(address token, uint256 amount) external nonReentrant {
        IERC20Minimal(token).safeTransferFrom(msg.sender, address(this), amount);
        _forceApprove(token, address(insuranceVault), amount);
        insuranceVault.depositInsuranceBond(token, amount);
        refreshCap(token);
    }

    function slashBond(address token, uint256 lossAmount, address recipient, bool injectToPool) external onlyOwner {
        insuranceVault.slashBond(token, lossAmount, recipient, injectToPool);
        refreshCap(token);
    }

    function _solvePair(uint16 i, uint16 j, uint256 dGrossWad)
        internal
        view
        returns (PairSolve memory solve, bool[] memory boundaryState)
    {
        if (!multiTickEnabled || _orbitTicks.length == 0) {
            (solve.xjPrime, solve.sxPrime, solve.sx2Prime, solve.feeRate) =
                orbitalMath.solveSwapWithFee(x[i], x[j], sumX, sumX2, dGrossWad, n, rInt, kBound, wBound, f0, f1, f2);
            solve.dNet = dGrossWad.mulWad(WAD - solve.feeRate);
            solve.outWad = x[j] - solve.xjPrime;
            solve.rIntPrime = rInt;
            solve.kBoundPrime = kBound;
            solve.wBoundPrime = wBound;
            solve.kIntMinTickPrime = kIntMinTick;
            solve.kBoundMaxTickPrime = kBoundMaxTick;
            return (solve, boundaryState);
        }

        TickCache memory cache = _buildTickCache();

        uint256 dNetEst = dGrossWad.mulWad(WAD - f0);
        (, uint256 sxEst, uint256 sx2Est,,,,,) =
            _executeSegmentedPair(x[i], x[j], sumX, sumX2, dNetEst, cache, rInt, kBound, wBound);
        solve.feeRate = orbitalMath.computeFee(sumX, sumX2, sxEst, sx2Est, n, f0, f1, f2);
        solve.dNet = dGrossWad.mulWad(WAD - solve.feeRate);

        for (uint256 t = 0; t < cache.boundary.length; ++t) {
            cache.boundary[t] = _orbitTicks[t].boundary;
        }

        (
            solve.xjPrime,
            solve.sxPrime,
            solve.sx2Prime,
            solve.rIntPrime,
            solve.kBoundPrime,
            solve.wBoundPrime,
            solve.kIntMinTickPrime,
            solve.kBoundMaxTickPrime
        ) = _executeSegmentedPair(x[i], x[j], sumX, sumX2, solve.dNet, cache, rInt, kBound, wBound);
        solve.outWad = x[j] - solve.xjPrime;
        return (solve, cache.boundary);
    }

    function _buildTickCache() internal view returns (TickCache memory cache) {
        uint256 len = _orbitTicks.length;
        cache.rt = new uint256[](len);
        cache.kNorm = new uint256[](len);
        cache.kAbs = new uint256[](len);
        cache.wBoundary = new uint256[](len);
        cache.boundary = new bool[](len);

        for (uint256 t = 0; t < len; ++t) {
            OrbitTick storage tick = _orbitTicks[t];
            cache.rt[t] = tick.rt;
            cache.kNorm[t] = tick.kNorm;
            cache.kAbs[t] = tick.kAbs;
            cache.wBoundary[t] = tick.wBoundary;
            cache.boundary[t] = tick.boundary;
        }
    }

    function _executeSegmentedPair(
        uint256 xiStart,
        uint256 xjStart,
        uint256 sumXStart,
        uint256 sumX2Start,
        uint256 dNet,
        TickCache memory cache,
        uint256 rIntStart,
        uint256 kBoundStart,
        uint256 wBoundStart
    )
        internal
        view
        returns (
            uint256 xjPrime,
            uint256 sumXPrime,
            uint256 sumX2Prime,
            uint256 rIntPrime,
            uint256 kBoundPrime,
            uint256 wBoundPrime,
            int24 kIntMinTickPrime,
            int24 kBoundMaxTickPrime
        )
    {
        if (dNet == 0) {
            (, uint256 kIntMinNorm,, bool hasBoundary, uint256 kBoundMaxNorm,) =
                _scanTickBounds(cache.boundary, cache.kNorm);
            return (
                xjStart,
                sumXStart,
                sumX2Start,
                rIntStart,
                kBoundStart,
                wBoundStart,
                _normToTick(kIntMinNorm),
                hasBoundary ? _normToTick(kBoundMaxNorm) : int24(0)
            );
        }

        uint256 sqrtN = _sqrtN();
        uint256 xiState = xiStart;
        uint256 xjState = xjStart;
        uint256 sState = sumXStart;
        uint256 qState = sumX2Start;
        uint256 remaining = dNet;
        uint256 rIntState = rIntStart;
        uint256 kBoundState = kBoundStart;
        uint256 wBoundState = wBoundStart;

        if (rIntState == 0) revert NoInteriorTick();

        for (uint256 seg = 0; seg < MAX_SEGMENTS_PER_SWAP; ++seg) {
            if (remaining == 0) break;

            (
                bool hasInterior,
                uint256 kIntMinNorm,
                uint256 kIntMinIndex,
                bool hasBoundary,
                uint256 kBoundMaxNorm,
                uint256 kBoundMaxIndex
            ) = _scanTickBounds(cache.boundary, cache.kNorm);
            if (!hasInterior) revert NoInteriorTick();

            uint256 alphaCurrentNorm = sState.divWad(sqrtN);
            (bool crosses, uint256 dPartial,, bool interiorToBoundary) = tickEngine.detectCrossing(
                alphaCurrentNorm,
                kIntMinNorm,
                hasBoundary ? kBoundMaxNorm : 0,
                xiState,
                xjState,
                remaining,
                rIntState,
                n
            );

            if (!crosses) {
                (xjState, sState, qState) = orbitalMath.solveSwap(
                    xiState, xjState, sState, qState, remaining, n, rIntState, kBoundState, wBoundState
                );
                xiState += remaining;
                remaining = 0;
                break;
            }

            if (dPartial == 0 || dPartial > remaining) revert TickCrossingFailed();
            (xjState, sState, qState) = orbitalMath.solveSwap(
                xiState, xjState, sState, qState, dPartial, n, rIntState, kBoundState, wBoundState
            );
            xiState += dPartial;
            remaining -= dPartial;

            if (interiorToBoundary) {
                if (cache.boundary[kIntMinIndex]) revert TickCrossingFailed();
                uint256 rt = cache.rt[kIntMinIndex];
                if (rIntState <= rt) revert NoInteriorTick();

                cache.boundary[kIntMinIndex] = true;
                rIntState -= rt;
                kBoundState += cache.kAbs[kIntMinIndex];
                wBoundState += cache.wBoundary[kIntMinIndex];
            } else {
                if (!hasBoundary || !cache.boundary[kBoundMaxIndex]) revert TickCrossingFailed();

                cache.boundary[kBoundMaxIndex] = false;
                rIntState += cache.rt[kBoundMaxIndex];
                kBoundState -= cache.kAbs[kBoundMaxIndex];
                wBoundState -= cache.wBoundary[kBoundMaxIndex];
            }
        }

        if (remaining != 0) revert SegmentLimit();

        (bool hasInterior_, uint256 kIntMinNorm_,, bool hasBoundary_, uint256 kBoundMaxNorm_,) =
            _scanTickBounds(cache.boundary, cache.kNorm);
        if (!hasInterior_) revert NoInteriorTick();

        xjPrime = xjState;
        sumXPrime = sState;
        sumX2Prime = qState;
        rIntPrime = rIntState;
        kBoundPrime = kBoundState;
        wBoundPrime = wBoundState;
        kIntMinTickPrime = _normToTick(kIntMinNorm_);
        kBoundMaxTickPrime = hasBoundary_ ? _normToTick(kBoundMaxNorm_) : int24(0);
    }

    function _scanTickBounds(bool[] memory boundaryState, uint256[] memory kNorm)
        internal
        pure
        returns (
            bool hasInterior,
            uint256 kIntMinNorm,
            uint256 kIntMinIndex,
            bool hasBoundary,
            uint256 kBoundMaxNorm,
            uint256 kBoundMaxIndex
        )
    {
        kIntMinNorm = type(uint256).max;
        for (uint256 t = 0; t < boundaryState.length; ++t) {
            if (boundaryState[t]) {
                if (!hasBoundary || kNorm[t] > kBoundMaxNorm) {
                    hasBoundary = true;
                    kBoundMaxNorm = kNorm[t];
                    kBoundMaxIndex = t;
                }
            } else if (!hasInterior || kNorm[t] < kIntMinNorm) {
                hasInterior = true;
                kIntMinNorm = kNorm[t];
                kIntMinIndex = t;
            }
        }
    }

    function _syncConsolidationFromTicks() internal {
        uint256 len = _orbitTicks.length;
        if (len == 0) revert TickConfigInvalid();

        uint256 rIntLocal;
        uint256 kBoundLocal;
        uint256 wBoundLocal;
        bool hasInterior;
        uint256 kIntMinNorm = type(uint256).max;
        bool hasBoundary;
        uint256 kBoundMaxNorm;

        for (uint256 t = 0; t < len; ++t) {
            OrbitTick storage tick = _orbitTicks[t];
            if (tick.boundary) {
                hasBoundary = true;
                kBoundLocal += tick.kAbs;
                wBoundLocal += tick.wBoundary;
                if (tick.kNorm > kBoundMaxNorm) kBoundMaxNorm = tick.kNorm;
            } else {
                hasInterior = true;
                rIntLocal += tick.rt;
                if (tick.kNorm < kIntMinNorm) kIntMinNorm = tick.kNorm;
            }
        }

        if (!hasInterior || rIntLocal == 0) revert NoInteriorTick();
        rInt = rIntLocal;
        kBound = kBoundLocal;
        wBound = wBoundLocal;
        kIntMinTick = _normToTick(kIntMinNorm);
        kBoundMaxTick = hasBoundary ? _normToTick(kBoundMaxNorm) : int24(0);
        emit ConsolidationStateUpdated(rInt, kBound, wBound, kIntMinTick, kBoundMaxTick);
    }

    function _commitOrbitTickTransition(bool[] memory boundaryState, PairSolve memory solve) internal {
        if (!multiTickEnabled) return;
        if (boundaryState.length != _orbitTicks.length) revert TickConfigInvalid();

        for (uint256 t = 0; t < boundaryState.length; ++t) {
            OrbitTick storage tick = _orbitTicks[t];
            if (tick.boundary != boundaryState[t]) {
                bool interiorToBoundary = !tick.boundary && boundaryState[t];
                tick.boundary = boundaryState[t];
                tickFeeGrowthOutsideX128[t] = feeGrowthPerTickUnitX128;
                emit OrbitTickCrossed(t, interiorToBoundary);
            }
        }

        rInt = solve.rIntPrime;
        kBound = solve.kBoundPrime;
        wBound = solve.wBoundPrime;
        kIntMinTick = solve.kIntMinTickPrime;
        kBoundMaxTick = solve.kBoundMaxTickPrime;
        emit ConsolidationStateUpdated(rInt, kBound, wBound, kIntMinTick, kBoundMaxTick);
    }

    function _updateFeeGrowthPerTick(uint256 feeAmountWad, uint256 activeInteriorLiquidity) internal {
        if (feeAmountWad == 0 || activeInteriorLiquidity == 0) return;
        uint256 delta = WadMath.mulDiv(feeAmountWad, X128, activeInteriorLiquidity);
        feeGrowthPerTickUnitX128 += delta;
        emit FeeGrowthPerTickUnitUpdated(feeGrowthPerTickUnitX128, feeAmountWad);
    }

    function _normToTick(uint256 normWad) internal pure returns (int24) {
        uint256 scaled = WadMath.mulDiv(normWad, 10_000, WAD);
        if (scaled > uint256(uint24(type(int24).max))) {
            return type(int24).max;
        }
        return int24(int256(scaled));
    }

    function _sqrtN() internal view returns (uint256) {
        return WadMath.sqrt(uint256(n) * WAD);
    }

    function _applyCapAndRefund(uint16 idx, uint256 actualNativeIn, address refundTo)
        internal
        returns (uint256 dGrossWad)
    {
        dGrossWad = WadMath.toWad(actualNativeIn, tokenDecimals[idx]);
        uint256 capRemaining = capWad[idx] > x[idx] ? capWad[idx] - x[idx] : 0;
        if (capRemaining == 0) revert CapExceeded();

        if (dGrossWad > capRemaining) {
            dGrossWad = capRemaining;
            uint256 usedNative = WadMath.fromWad(dGrossWad, tokenDecimals[idx]);
            uint256 refund = actualNativeIn > usedNative ? actualNativeIn - usedNative : 0;
            if (refund > 0) {
                tokenList[idx].safeTransfer(refundTo, refund);
            }
        }

        if (dGrossWad == 0) revert CapExceeded();
    }

    function _quoteExactOutWad(uint16 i, uint16 j, uint256 outTargetWad, uint256 maxInWad)
        internal
        view
        returns (uint256)
    {
        uint256 low;
        uint256 high = maxInWad;

        for (uint256 iter = 0; iter < 48; ++iter) {
            if (low >= high) break;
            uint256 mid = (low + high) >> 1;
            (PairSolve memory solve,) = _solvePair(i, j, mid);
            if (solve.outWad >= outTargetWad) {
                high = mid;
            } else {
                low = mid + 1;
            }
        }

        (PairSolve memory finalSolve,) = _solvePair(i, j, high);
        if (finalSolve.outWad < outTargetWad) revert MaxAmountInExceeded();
        return high;
    }

    function _recordObservation(uint16 idx) internal {
        if (sumX == 0) return;

        uint256 ratio = WadMath.mulDiv(x[idx], uint256(n) * WAD, sumX);
        if (ratio == 0) return;

        uint256 dev = WadMath.absLog2DeviationFromOne(ratio);

        uint16 head = _obsHead[idx];
        uint16 size = _obsSize[idx];
        uint16 slot;

        if (size < OBS_CAPACITY) {
            slot = uint16((uint256(head) + size) % OBS_CAPACITY);
            _obsSize[idx] = size + 1;
        } else {
            slot = head;
            Observation storage oldObs = _observations[idx][slot];
            _obsDeviationSum[idx] -= oldObs.deviation;
            _obsHead[idx] = uint16((head + 1) % OBS_CAPACITY);
        }

        _observations[idx][slot] = Observation({timestamp: uint40(block.timestamp), deviation: uint216(dev)});
        _obsDeviationSum[idx] += dev;

        _evaluateAutoQuarantine(idx);

        emit ObservationRecorded(address(tokenList[idx]), dev, uint40(block.timestamp));
    }

    function _evaluateAutoQuarantine(uint16 idx) internal {
        uint16 size = _obsSize[idx];
        if (size < MIN_OBSERVATIONS) return;

        uint16 head = _obsHead[idx];
        Observation storage oldest = _observations[idx][head];
        if (oldest.timestamp == 0 || block.timestamp - oldest.timestamp < MIN_TWAP_WINDOW) return;

        uint256 avgDev = _obsDeviationSum[idx] / size;
        uint8 state = quarantineState[idx];

        if (state == QUARANTINE_NONE && avgDev >= warningDeviation) {
            quarantineState[idx] = QUARANTINE_WARNING;
            warningSince[idx] = uint40(block.timestamp);
            emit AutoQuarantine(address(tokenList[idx]), QUARANTINE_WARNING, avgDev);
            return;
        }

        if (state == QUARANTINE_WARNING) {
            if (avgDev < recoverDeviation) {
                quarantineState[idx] = QUARANTINE_NONE;
                warningSince[idx] = 0;
                emit AutoQuarantine(address(tokenList[idx]), QUARANTINE_NONE, avgDev);
            } else if (avgDev >= fullDeviation && block.timestamp - warningSince[idx] >= MIN_TWAP_WINDOW) {
                quarantineState[idx] = QUARANTINE_FULL;
                emit AutoQuarantine(address(tokenList[idx]), QUARANTINE_FULL, avgDev);
            }
            return;
        }

        if (state == QUARANTINE_FULL && avgDev < recoverDeviation) {
            quarantineState[idx] = QUARANTINE_WARNING;
            warningSince[idx] = uint40(block.timestamp);
            emit AutoQuarantine(address(tokenList[idx]), QUARANTINE_WARNING, avgDev);
        }
    }

    function _recomputeAggregates() internal {
        uint256 s;
        uint256 q;

        for (uint256 i = 0; i < n; ++i) {
            uint256 reserve = x[i];
            s += reserve;
            q += reserve * reserve;
        }

        sumX = s;
        sumX2 = q;
    }

    function _recomputeRIntSingleTick() internal {
        if (sumX == 0) {
            rInt = 0;
            return;
        }

        uint256 nMinusOne = uint256(n) - 1;
        uint256 sSq = sumX * sumX;
        uint256 scaledQ = nMinusOne * sumX2;

        uint256 candidate;
        if (sSq > scaledQ) {
            uint256 root = WadMath.sqrt(sSq - scaledQ);
            candidate = (sumX + root) / nMinusOne;
        } else {
            candidate = sumX / nMinusOne;
        }

        uint256 maxReserve;
        for (uint256 i = 0; i < n; ++i) {
            if (x[i] > maxReserve) maxReserve = x[i];
        }

        if (candidate <= maxReserve) {
            candidate = maxReserve + MIN_RESERVE;
        }

        rInt = candidate;
    }

    function _refreshAllCapsInternal() internal {
        for (uint256 i = 0; i < n; ++i) {
            address token = address(tokenList[i]);
            uint256 bondNative = insuranceVault.bondOf(token);
            uint256 bondWad = WadMath.toWad(bondNative, tokenDecimals[i]);

            uint256 byBond = baseCapWad + betaWad.mulWad(bondWad);
            uint256 cap_ = byBond;
            if (sumX != 0) {
                uint256 tvlBound = (sumX / n) + baseCapWad;
                if (tvlBound < cap_) cap_ = tvlBound;
            }

            capWad[i] = cap_;
            emit CapUpdated(token, cap_);
        }
    }

    function _indexOf(address token) internal view returns (uint16 idx) {
        uint16 plusOne = _indexPlusOne[token];
        if (plusOne == 0) revert InvalidToken();
        idx = plusOne - 1;
    }

    function _forceApprove(address token, address spender, uint256 amount) internal {
        (bool success,) = token.call(abi.encodeWithSelector(IERC20Minimal.approve.selector, spender, 0));
        if (!success) revert InvalidState();
        (success,) = token.call(abi.encodeWithSelector(IERC20Minimal.approve.selector, spender, amount));
        if (!success) revert InvalidState();
    }
}
