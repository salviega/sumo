// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import {BaseHook} from "@openzeppelin/uniswap-hooks/src/base/BaseHook.sol";
import {CurrencySettler} from "@openzeppelin/uniswap-hooks/src/utils/CurrencySettler.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";

import {Hooks} from "@uniswap/v4-core/src/libraries/Hooks.sol";
import {IHooks} from "@uniswap/v4-core/src/interfaces/IHooks.sol";
import {IPoolManager, SwapParams, ModifyLiquidityParams} from "@uniswap/v4-core/src/interfaces/IPoolManager.sol";
import {IUnlockCallback} from "@uniswap/v4-core/src/interfaces/callback/IUnlockCallback.sol";
import {PoolKey} from "@uniswap/v4-core/src/types/PoolKey.sol";
import {PoolId} from "@uniswap/v4-core/src/types/PoolId.sol";
import {Currency} from "@uniswap/v4-core/src/types/Currency.sol";
import {BalanceDelta} from "@uniswap/v4-core/src/types/BalanceDelta.sol";
import {BeforeSwapDelta, BeforeSwapDeltaLibrary} from "@uniswap/v4-core/src/types/BeforeSwapDelta.sol";
import {LPFeeLibrary} from "@uniswap/v4-core/src/libraries/LPFeeLibrary.sol";
import {StateLibrary} from "@uniswap/v4-core/src/libraries/StateLibrary.sol";
import {TransientStateLibrary} from "@uniswap/v4-core/src/libraries/TransientStateLibrary.sol";
import {TickMath} from "@uniswap/v4-core/src/libraries/TickMath.sol";
import {SqrtPriceMath} from "@uniswap/v4-core/src/libraries/SqrtPriceMath.sol";
import {FullMath} from "@uniswap/v4-core/src/libraries/FullMath.sol";
import {FixedPoint128} from "@uniswap/v4-core/src/libraries/FixedPoint128.sol";
import {LiquidityAmounts} from "@uniswap/v4-periphery/src/libraries/LiquidityAmounts.sol";

import {IBinaryMarket} from "./interfaces/IBinaryMarket.sol";
import {SumoShare, SumoShareDeployer} from "./SumoShare.sol";
import {FeeCurve} from "./libraries/FeeCurve.sol";
import {PriceMath} from "./libraries/PriceMath.sol";

/// @title SUMO hook
/// @notice Makes the YES/USDC and NO/USDC pools of a binary prediction market
/// behave as one pair that always sums to 1. The hook owns all liquidity in
/// both pools; LPs hold shares of the pair. After every swap it moves the
/// sibling pool to 1 - p and rebalances inventory with split/merge, and it
/// charges a fee that rises as resolution approaches (spec 04 and 05).
contract SumoHook is BaseHook, IUnlockCallback {
    using StateLibrary for IPoolManager;
    using TransientStateLibrary for IPoolManager;
    using CurrencySettler for Currency;
    using SafeERC20 for IERC20;

    error MarketAlreadyRegistered();
    error UnknownMarket();
    error MarketNotActive();
    error OnlyHookInitializes();
    error OnlyHookLiquidity();
    error PriceOutOfBounds();
    error PairOutOfBalance();
    error ZeroAmount();
    error Slippage();

    event MarketCreated(IBinaryMarket indexed market, PoolId yesPool, PoolId noPool, SumoShare shares);
    event Deposit(IBinaryMarket indexed market, address indexed account, uint256 amount, uint256 shares);
    event Withdraw(
        IBinaryMarket indexed market, address indexed account, uint256 shares, uint256 usdc, uint256 yes, uint256 no
    );
    event Rebalanced(IBinaryMarket indexed market, uint256 pYes, uint256 pNo);
    event FeeCharged(IBinaryMarket indexed market, PoolId indexed poolId, uint24 fee);

    enum Status {
        Active,
        Closed,
        Resolved
    }

    struct Pair {
        PoolKey yesKey;
        PoolKey noKey;
        SumoShare shares;
        FeeCurve.Params fee;
        uint64 resolutionTime;
        uint128 yesLiquidity;
        uint128 noLiquidity;
        // Tokens the pair owns outside the pools: leftovers of splits, merges
        // and collected fees. Tracked per pair because USDC is shared.
        uint256 idleUsdc;
        uint256 idleYes;
        uint256 idleNo;
        uint256 swapCount;
    }

    /// @notice What the demo screen shows for a pair, all read on-chain.
    struct PairState {
        uint256 pYes;
        uint256 pNo;
        uint256 usdc;
        uint256 yes;
        uint256 no;
        uint256 value;
        uint256 totalShares;
        uint24 feeNow;
        Status status;
        uint256 swapCount;
    }

    enum Action {
        Deposit,
        Withdraw
    }

    uint256 internal constant ONE = 1e18;
    /// @dev One tick is a 0.01% price move: the tolerance for YES + NO = 1.
    uint256 internal constant ONE_TICK = 1e14;
    uint256 internal constant MIN_PRICE = 0.01e18;
    uint256 internal constant MAX_PRICE = 0.99e18;
    int24 internal constant TICK_SPACING = 60;

    SumoShareDeployer public immutable shareDeployer;
    mapping(IBinaryMarket => Pair) internal pairs;
    mapping(PoolId => IBinaryMarket) public marketOf;

    constructor(IPoolManager poolManager_, SumoShareDeployer shareDeployer_) BaseHook(poolManager_) {
        shareDeployer = shareDeployer_;
    }

    function getHookPermissions() public pure override returns (Hooks.Permissions memory) {
        return Hooks.Permissions({
            beforeInitialize: true,
            afterInitialize: false,
            beforeAddLiquidity: true,
            afterAddLiquidity: false,
            beforeRemoveLiquidity: true,
            afterRemoveLiquidity: false,
            beforeSwap: true,
            afterSwap: true,
            beforeDonate: false,
            afterDonate: false,
            beforeSwapReturnDelta: false,
            afterSwapReturnDelta: false,
            afterAddLiquidityReturnDelta: false,
            afterRemoveLiquidityReturnDelta: false
        });
    }

    // ---------------------------------------------------------------------
    // Markets
    // ---------------------------------------------------------------------

    /// @notice Registers a binary market and creates its YES/USDC and NO/USDC
    /// pools at `initialYesPrice`. Fee parameters can never change afterwards.
    function createMarket(IBinaryMarket market, FeeCurve.Params calldata fee, uint256 initialYesPrice)
        external
        returns (SumoShare shares)
    {
        Pair storage pair = pairs[market];
        if (address(pair.shares) != address(0)) revert MarketAlreadyRegistered();
        FeeCurve.validate(fee);
        if (initialYesPrice < MIN_PRICE || initialYesPrice > MAX_PRICE) revert PriceOutOfBounds();
        uint64 resolutionTime = market.resolutionTime();
        if (resolutionTime <= block.timestamp) revert MarketNotActive();

        IERC20 collateral = market.collateral();
        pair.yesKey = _poolKey(address(market.yesToken()), address(collateral));
        pair.noKey = _poolKey(address(market.noToken()), address(collateral));
        pair.fee = fee;
        pair.resolutionTime = resolutionTime;
        shares = shareDeployer.deploy();
        pair.shares = shares;
        marketOf[pair.yesKey.toId()] = market;
        marketOf[pair.noKey.toId()] = market;

        collateral.forceApprove(address(market), type(uint256).max);

        // The hook is the caller, so the PoolManager skips beforeInitialize.
        poolManager.initialize(pair.yesKey, PriceMath.toSqrtPriceX96(initialYesPrice, _outcomeIsToken0(pair.yesKey)));
        poolManager.initialize(
            pair.noKey, PriceMath.toSqrtPriceX96(ONE - initialYesPrice, _outcomeIsToken0(pair.noKey))
        );

        emit MarketCreated(market, pair.yesKey.toId(), pair.noKey.toId(), shares);
    }

    // ---------------------------------------------------------------------
    // Liquidity
    // ---------------------------------------------------------------------

    /// @notice Deposits USDC into the pair. Half is split into YES + NO, and
    /// both pools get liquidity at the current price.
    function deposit(IBinaryMarket market, uint256 amount, uint256 minShares) external returns (uint256 shares) {
        Pair storage pair = _pair(market);
        if (_status(market, pair) != Status.Active) revert MarketNotActive();
        if (amount == 0) revert ZeroAmount();

        market.collateral().safeTransferFrom(msg.sender, address(this), amount);
        shares = abi.decode(poolManager.unlock(abi.encode(Action.Deposit, market, msg.sender, amount)), (uint256));
        if (shares < minShares) revert Slippage();
    }

    /// @notice Burns `shares` and returns their part of the pair: every
    /// YES + NO pair merged into USDC, plus the leftover side.
    function withdraw(IBinaryMarket market, uint256 shares, uint256 minUsdc)
        external
        returns (uint256 usdcOut, uint256 yesOut, uint256 noOut)
    {
        _pair(market);
        if (shares == 0) revert ZeroAmount();
        (usdcOut, yesOut, noOut) = abi.decode(
            poolManager.unlock(abi.encode(Action.Withdraw, market, msg.sender, shares)), (uint256, uint256, uint256)
        );
        if (usdcOut < minUsdc) revert Slippage();
    }

    function unlockCallback(bytes calldata data) external onlyPoolManager returns (bytes memory) {
        (Action action, IBinaryMarket market, address account, uint256 amount) =
            abi.decode(data, (Action, IBinaryMarket, address, uint256));
        Pair storage pair = pairs[market];
        if (action == Action.Deposit) return abi.encode(_deposit(market, pair, account, amount));
        return _withdraw(market, pair, account, amount);
    }

    function _deposit(IBinaryMarket market, Pair storage pair, address account, uint256 amount)
        internal
        returns (uint256 shares)
    {
        // Collect fees first, so the price of a share includes them.
        _modify(pair, true, 0);
        _modify(pair, false, 0);
        uint256 supply = pair.shares.totalSupply();
        // Rounds down: the new LP never gets more than what it brings.
        shares = supply == 0 ? amount : amount * supply / _value(pair);

        // With s = amount / 2 split into YES + NO, the YES pool takes s YES and
        // s * p USDC, the NO pool s NO and s * (1 - p) USDC: exactly `amount`.
        uint256 half = amount / 2;
        market.split(half);
        pair.idleYes += half;
        pair.idleNo += half;
        pair.idleUsdc += amount - half;

        _deploy(pair, true);
        _deploy(pair, false);
        _settleAll(pair);

        pair.shares.mint(account, shares);
        emit Deposit(market, account, amount, shares);
    }

    function _withdraw(IBinaryMarket market, Pair storage pair, address account, uint256 shares)
        internal
        returns (bytes memory)
    {
        uint256 supply = pair.shares.totalSupply();
        pair.shares.burn(account, shares);

        // Collect fees first, so the idle balances below include them.
        _modify(pair, true, 0);
        _modify(pair, false, 0);

        uint256 usdcOut = pair.idleUsdc * shares / supply;
        uint256 yesOut = pair.idleYes * shares / supply;
        uint256 noOut = pair.idleNo * shares / supply;
        pair.idleUsdc -= usdcOut;
        pair.idleYes -= yesOut;
        pair.idleNo -= noOut;

        (uint256 usdcFromYes, uint256 yesFromPool) = _removeShare(pair, true, shares, supply);
        (uint256 usdcFromNo, uint256 noFromPool) = _removeShare(pair, false, shares, supply);
        usdcOut += usdcFromYes + usdcFromNo;
        yesOut += yesFromPool;
        noOut += noFromPool;
        _settleAll(pair);

        uint256 pairs_ = yesOut < noOut ? yesOut : noOut;
        if (pairs_ > 0) {
            market.merge(pairs_);
            usdcOut += pairs_;
            yesOut -= pairs_;
            noOut -= pairs_;
        }

        _send(market.collateral(), account, usdcOut);
        _send(market.yesToken(), account, yesOut);
        _send(market.noToken(), account, noOut);

        emit Withdraw(market, account, shares, usdcOut, yesOut, noOut);
        return abi.encode(usdcOut, yesOut, noOut);
    }

    /// @dev Removes `shares / supply` of one pool's liquidity and returns the
    /// principal (outcome and USDC) without adding it to the idle balances.
    function _removeShare(Pair storage pair, bool yesSide, uint256 shares, uint256 supply)
        internal
        returns (uint256 usdcAmount, uint256 outcomeAmount)
    {
        uint128 liquidity = yesSide ? pair.yesLiquidity : pair.noLiquidity;
        uint128 toRemove = uint128(uint256(liquidity) * shares / supply);
        if (toRemove == 0) return (0, 0);

        (uint256 idleUsdcBefore, uint256 idleOutcomeBefore) = (pair.idleUsdc, yesSide ? pair.idleYes : pair.idleNo);
        _modify(pair, yesSide, -int256(uint256(toRemove)));
        usdcAmount = pair.idleUsdc - idleUsdcBefore;
        outcomeAmount = (yesSide ? pair.idleYes : pair.idleNo) - idleOutcomeBefore;
        pair.idleUsdc = idleUsdcBefore;
        if (yesSide) pair.idleYes = idleOutcomeBefore;
        else pair.idleNo = idleOutcomeBefore;
    }

    function _send(IERC20 token, address to, uint256 amount) internal {
        if (amount > 0) token.safeTransfer(to, amount);
    }

    // ---------------------------------------------------------------------
    // Hook callbacks
    // ---------------------------------------------------------------------

    /// @dev The PoolManager skips a hook's callbacks when the hook itself is
    /// the caller (Hooks.noSelfCall). Anything that reaches these comes from
    /// someone else, and SUMO pools only accept the hook.
    function _beforeInitialize(address, PoolKey calldata, uint160) internal pure override returns (bytes4) {
        revert OnlyHookInitializes();
    }

    function _beforeAddLiquidity(address, PoolKey calldata, ModifyLiquidityParams calldata, bytes calldata)
        internal
        pure
        override
        returns (bytes4)
    {
        revert OnlyHookLiquidity();
    }

    function _beforeRemoveLiquidity(address, PoolKey calldata, ModifyLiquidityParams calldata, bytes calldata)
        internal
        pure
        override
        returns (bytes4)
    {
        revert OnlyHookLiquidity();
    }

    function _beforeSwap(address, PoolKey calldata key, SwapParams calldata, bytes calldata)
        internal
        override
        returns (bytes4, BeforeSwapDelta, uint24)
    {
        IBinaryMarket market = marketOf[key.toId()];
        Pair storage pair = pairs[market];
        if (_status(market, pair) != Status.Active) revert MarketNotActive();

        uint24 fee = FeeCurve.fee(pair.fee, pair.resolutionTime, block.timestamp);
        pair.swapCount++;
        emit FeeCharged(market, key.toId(), fee);
        return (this.beforeSwap.selector, BeforeSwapDeltaLibrary.ZERO_DELTA, fee | LPFeeLibrary.OVERRIDE_FEE_FLAG);
    }

    function _afterSwap(address, PoolKey calldata key, SwapParams calldata, BalanceDelta, bytes calldata)
        internal
        override
        returns (bytes4, int128)
    {
        IBinaryMarket market = marketOf[key.toId()];
        _rebalance(market, pairs[market], PoolId.unwrap(key.toId()) == PoolId.unwrap(pairs[market].yesKey.toId()));
        return (this.afterSwap.selector, 0);
    }

    // ---------------------------------------------------------------------
    // Rebalance
    // ---------------------------------------------------------------------

    /// @dev After a swap on one pool, move the sibling to 1 - p:
    /// 1. take all of the hook's liquidity out of the sibling;
    /// 2. with no liquidity left, a 1-wei swap moves its price to the target
    ///    without exchanging tokens;
    /// 3. split or merge so outcome and USDC have equal value at that price;
    /// 4. put the liquidity back, and check YES + NO = 1.
    function _rebalance(IBinaryMarket market, Pair storage pair, bool fromYes) internal {
        uint256 swappedPrice = _price(fromYes ? pair.yesKey : pair.noKey);
        if (swappedPrice < MIN_PRICE || swappedPrice > MAX_PRICE) revert PriceOutOfBounds();
        uint256 target = ONE - swappedPrice;
        bool siblingIsYes = !fromYes;
        PoolKey memory sibling = siblingIsYes ? pair.yesKey : pair.noKey;

        uint128 liquidity = siblingIsYes ? pair.yesLiquidity : pair.noLiquidity;
        if (liquidity > 0) _modify(pair, siblingIsYes, -int256(uint256(liquidity)));

        uint160 targetSqrtPrice = PriceMath.toSqrtPriceX96(target, _outcomeIsToken0(sibling));
        (uint160 current,,,) = poolManager.getSlot0(sibling.toId());
        if (current != targetSqrtPrice) {
            poolManager.swap(
                sibling,
                SwapParams({
                    zeroForOne: targetSqrtPrice < current,
                    amountSpecified: -1,
                    sqrtPriceLimitX96: targetSqrtPrice
                }),
                ""
            );
        }
        // Split and merge need the tokens in hand, not as PoolManager credit.
        _settleAll(pair);

        uint256 siblingOutcome = siblingIsYes ? pair.idleYes : pair.idleNo;
        uint256 otherOutcome = siblingIsYes ? pair.idleNo : pair.idleYes;
        uint256 outcomeValue = siblingOutcome * target / ONE;
        if (pair.idleUsdc > outcomeValue) {
            // split s: (outcome + s) * t = usdc - s
            uint256 toSplit = (pair.idleUsdc - outcomeValue) * ONE / (ONE + target);
            if (toSplit > 0) {
                market.split(toSplit);
                pair.idleUsdc -= toSplit;
                siblingOutcome += toSplit;
                otherOutcome += toSplit;
            }
        } else if (outcomeValue > pair.idleUsdc) {
            // merge m: (outcome - m) * t = usdc + m, limited by the other side
            uint256 toMerge = (outcomeValue - pair.idleUsdc) * ONE / (ONE + target);
            if (toMerge > otherOutcome) toMerge = otherOutcome;
            if (toMerge > 0) {
                market.merge(toMerge);
                pair.idleUsdc += toMerge;
                siblingOutcome -= toMerge;
                otherOutcome -= toMerge;
            }
        }
        if (siblingIsYes) (pair.idleYes, pair.idleNo) = (siblingOutcome, otherOutcome);
        else (pair.idleNo, pair.idleYes) = (siblingOutcome, otherOutcome);

        _deploy(pair, siblingIsYes);
        _settleAll(pair);

        uint256 pYes = _price(pair.yesKey);
        uint256 pNo = _price(pair.noKey);
        uint256 sum = pYes + pNo;
        if (sum > ONE + ONE_TICK || sum + ONE_TICK < ONE) revert PairOutOfBalance();
        emit Rebalanced(market, pYes, pNo);
    }

    // ---------------------------------------------------------------------
    // Pool plumbing
    // ---------------------------------------------------------------------

    /// @dev Puts as much of the idle outcome and USDC as fits at the current
    /// price into one pool, full range.
    function _deploy(Pair storage pair, bool yesSide) internal {
        PoolKey memory key = yesSide ? pair.yesKey : pair.noKey;
        (uint160 sqrtPriceX96,,,) = poolManager.getSlot0(key.toId());
        bool outcomeIsToken0 = _outcomeIsToken0(key);
        uint256 outcomeAmount = yesSide ? pair.idleYes : pair.idleNo;
        uint128 liquidity = LiquidityAmounts.getLiquidityForAmounts(
            sqrtPriceX96,
            TickMath.getSqrtPriceAtTick(TickMath.minUsableTick(TICK_SPACING)),
            TickMath.getSqrtPriceAtTick(TickMath.maxUsableTick(TICK_SPACING)),
            outcomeIsToken0 ? outcomeAmount : pair.idleUsdc,
            outcomeIsToken0 ? pair.idleUsdc : outcomeAmount
        );
        if (liquidity > 0) _modify(pair, yesSide, int256(uint256(liquidity)));
    }

    /// @dev Changes the hook's position in one pool and moves the tokens in
    /// or out of the idle balances (fees collected on the way included).
    function _modify(Pair storage pair, bool yesSide, int256 liquidityDelta) internal {
        PoolKey memory key = yesSide ? pair.yesKey : pair.noKey;
        uint128 current = yesSide ? pair.yesLiquidity : pair.noLiquidity;
        if (current == 0 && liquidityDelta <= 0) return;

        (BalanceDelta delta,) = poolManager.modifyLiquidity(
            key,
            ModifyLiquidityParams({
                tickLower: TickMath.minUsableTick(TICK_SPACING),
                tickUpper: TickMath.maxUsableTick(TICK_SPACING),
                liquidityDelta: liquidityDelta,
                salt: 0
            }),
            ""
        );

        uint128 updated = uint128(int128(current) + int128(liquidityDelta));
        if (yesSide) pair.yesLiquidity = updated;
        else pair.noLiquidity = updated;

        bool outcomeIsToken0 = _outcomeIsToken0(key);
        int128 outcomeDelta = outcomeIsToken0 ? delta.amount0() : delta.amount1();
        int128 usdcDelta = outcomeIsToken0 ? delta.amount1() : delta.amount0();
        pair.idleUsdc = _apply(pair.idleUsdc, usdcDelta);
        if (yesSide) pair.idleYes = _apply(pair.idleYes, outcomeDelta);
        else pair.idleNo = _apply(pair.idleNo, outcomeDelta);
    }

    function _apply(uint256 balance, int128 delta) internal pure returns (uint256) {
        return delta >= 0 ? balance + uint128(delta) : balance - uint128(-delta);
    }

    /// @dev Settles every open delta of the pair's three currencies: pays
    /// debts from the hook's balance and takes credits into it.
    function _settleAll(Pair storage pair) internal {
        Currency usdc = _usdc(pair.yesKey);
        _settle(usdc);
        _settle(_outcome(pair.yesKey, usdc));
        _settle(_outcome(pair.noKey, usdc));
    }

    function _settle(Currency currency) internal {
        int256 delta = poolManager.currencyDelta(address(this), currency);
        if (delta < 0) currency.settle(poolManager, address(this), uint256(-delta), false);
        else if (delta > 0) currency.take(poolManager, address(this), uint256(delta), false);
    }

    // ---------------------------------------------------------------------
    // Views
    // ---------------------------------------------------------------------

    function pairState(IBinaryMarket market) external view returns (PairState memory state) {
        Pair storage pair = _pair(market);
        state.pYes = _price(pair.yesKey);
        state.pNo = _price(pair.noKey);
        (state.usdc, state.yes, state.no) = _holdings(pair);
        state.value = state.usdc + state.yes * state.pYes / ONE + state.no * state.pNo / ONE;
        state.totalShares = pair.shares.totalSupply();
        state.status = _status(market, pair);
        state.feeNow = state.status == Status.Active ? FeeCurve.fee(pair.fee, pair.resolutionTime, block.timestamp) : 0;
        state.swapCount = pair.swapCount;
    }

    /// @notice Tokens the pair holds outside the pools.
    function idleBalances(IBinaryMarket market) external view returns (uint256 usdc, uint256 yes, uint256 no) {
        Pair storage pair = _pair(market);
        return (pair.idleUsdc, pair.idleYes, pair.idleNo);
    }

    function poolKeys(IBinaryMarket market) external view returns (PoolKey memory yesKey, PoolKey memory noKey) {
        Pair storage pair = _pair(market);
        return (pair.yesKey, pair.noKey);
    }

    function shareToken(IBinaryMarket market) external view returns (SumoShare) {
        return _pair(market).shares;
    }

    function status(IBinaryMarket market) external view returns (Status) {
        return _status(market, _pair(market));
    }

    function _value(Pair storage pair) internal view returns (uint256) {
        (uint256 usdc, uint256 yes, uint256 no) = _holdings(pair);
        return usdc + yes * _price(pair.yesKey) / ONE + no * _price(pair.noKey) / ONE;
    }

    /// @dev Everything the pair owns: tokens behind its liquidity, fees not
    /// collected yet, and idle balances.
    function _holdings(Pair storage pair) internal view returns (uint256 usdc, uint256 yes, uint256 no) {
        (uint256 usdcInYes, uint256 yesInPool) = _amounts(pair.yesKey, pair.yesLiquidity);
        (uint256 usdcInNo, uint256 noInPool) = _amounts(pair.noKey, pair.noLiquidity);
        usdc = pair.idleUsdc + usdcInYes + usdcInNo;
        yes = pair.idleYes + yesInPool;
        no = pair.idleNo + noInPool;
    }

    function _amounts(PoolKey memory key, uint128 liquidity)
        internal
        view
        returns (uint256 usdcAmount, uint256 outcomeAmount)
    {
        if (liquidity == 0) return (0, 0);
        PoolId id = key.toId();
        (uint160 sqrtPriceX96,,,) = poolManager.getSlot0(id);
        int24 tickLower = TickMath.minUsableTick(TICK_SPACING);
        int24 tickUpper = TickMath.maxUsableTick(TICK_SPACING);
        uint256 amount0 =
            SqrtPriceMath.getAmount0Delta(sqrtPriceX96, TickMath.getSqrtPriceAtTick(tickUpper), liquidity, false);
        uint256 amount1 =
            SqrtPriceMath.getAmount1Delta(TickMath.getSqrtPriceAtTick(tickLower), sqrtPriceX96, liquidity, false);

        (, uint256 last0, uint256 last1) =
            poolManager.getPositionInfo(id, address(this), tickLower, tickUpper, bytes32(0));
        (uint256 inside0, uint256 inside1) = poolManager.getFeeGrowthInside(id, tickLower, tickUpper);
        unchecked {
            amount0 += FullMath.mulDiv(inside0 - last0, liquidity, FixedPoint128.Q128);
            amount1 += FullMath.mulDiv(inside1 - last1, liquidity, FixedPoint128.Q128);
        }
        (outcomeAmount, usdcAmount) = _outcomeIsToken0(key) ? (amount0, amount1) : (amount1, amount0);
    }

    function _status(IBinaryMarket market, Pair storage pair) internal view returns (Status) {
        if (market.resolved()) return Status.Resolved;
        if (block.timestamp >= pair.resolutionTime) return Status.Closed;
        return Status.Active;
    }

    function _pair(IBinaryMarket market) internal view returns (Pair storage pair) {
        pair = pairs[market];
        if (address(pair.shares) == address(0)) revert UnknownMarket();
    }

    function _price(PoolKey memory key) internal view returns (uint256) {
        (uint160 sqrtPriceX96,,,) = poolManager.getSlot0(key.toId());
        return PriceMath.outcomePrice(sqrtPriceX96, _outcomeIsToken0(key));
    }

    function _poolKey(address outcome, address collateral) internal view returns (PoolKey memory) {
        (address token0, address token1) = outcome < collateral ? (outcome, collateral) : (collateral, outcome);
        return PoolKey({
            currency0: Currency.wrap(token0),
            currency1: Currency.wrap(token1),
            fee: LPFeeLibrary.DYNAMIC_FEE_FLAG,
            tickSpacing: TICK_SPACING,
            hooks: IHooks(address(this))
        });
    }

    /// @dev In a SUMO pool one side is the outcome and the other the USDC;
    /// the outcome is token0 when its address sorts first.
    function _outcomeIsToken0(PoolKey memory key) internal view returns (bool) {
        return Currency.unwrap(key.currency1) == Currency.unwrap(_usdc(key));
    }

    function _usdc(PoolKey memory key) internal view returns (Currency) {
        IBinaryMarket market = marketOf[key.toId()];
        return Currency.wrap(address(market.collateral()));
    }

    function _outcome(PoolKey memory key, Currency usdc) internal pure returns (Currency) {
        return Currency.unwrap(key.currency0) == Currency.unwrap(usdc) ? key.currency1 : key.currency0;
    }
}
