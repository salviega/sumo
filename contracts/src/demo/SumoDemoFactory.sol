// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import {CurrencySettler} from "@openzeppelin/uniswap-hooks/src/utils/CurrencySettler.sol";

import {IHooks} from "@uniswap/v4-core/src/interfaces/IHooks.sol";
import {IPoolManager, ModifyLiquidityParams} from "@uniswap/v4-core/src/interfaces/IPoolManager.sol";
import {IUnlockCallback} from "@uniswap/v4-core/src/interfaces/callback/IUnlockCallback.sol";
import {PoolKey} from "@uniswap/v4-core/src/types/PoolKey.sol";
import {Currency} from "@uniswap/v4-core/src/types/Currency.sol";
import {StateLibrary} from "@uniswap/v4-core/src/libraries/StateLibrary.sol";
import {TransientStateLibrary} from "@uniswap/v4-core/src/libraries/TransientStateLibrary.sol";
import {TickMath} from "@uniswap/v4-core/src/libraries/TickMath.sol";
import {LiquidityAmounts} from "@uniswap/v4-periphery/src/libraries/LiquidityAmounts.sol";

import {SumoHook} from "../SumoHook.sol";
import {FeeCurve} from "../libraries/FeeCurve.sol";
import {PriceMath} from "../libraries/PriceMath.sol";
import {PositionMath} from "../libraries/PositionMath.sol";
import {MockUSDC} from "../mocks/MockUSDC.sol";
import {MockBinaryMarket} from "../mocks/MockBinaryMarket.sol";

/// @notice The demo's single signature (spec 04 §4.1): one call creates a
/// question on a mock market, a SUMO pair and a plain pair (v4 pools without
/// a hook), and funds each with the same 2,000 test USDC at 0.50.
contract SumoDemoFactory is IUnlockCallback {
    using StateLibrary for IPoolManager;
    using TransientStateLibrary for IPoolManager;
    using CurrencySettler for Currency;

    error EmptyQuestion();
    error OnlyPoolManager();

    event QuestionCreated(uint256 indexed id, MockBinaryMarket market, address indexed creator, string question);

    struct Question {
        MockBinaryMarket market;
        PoolKey plainYesKey;
        PoolKey plainNoKey;
        uint128 plainYesLiquidity;
        uint128 plainNoLiquidity;
        address creator;
    }

    /// @notice The plain pair's LP position, valued like the SUMO pair.
    struct PlainState {
        uint256 pYes;
        uint256 pNo;
        uint256 usdc;
        uint256 yes;
        uint256 no;
        uint256 value;
    }

    /// @notice What each LP starts with, in USDC.
    uint256 public constant SEED = 2_000e6;
    uint24 public constant PLAIN_FEE = 3000;
    int24 internal constant TICK_SPACING = 60;
    uint256 internal constant ONE = 1e18;

    SumoHook public immutable hook;
    IPoolManager public immutable poolManager;
    MockUSDC public immutable usdc;

    Question[] internal questions;

    constructor(SumoHook hook_, MockUSDC usdc_) {
        hook = hook_;
        poolManager = hook_.poolManager();
        usdc = usdc_;
    }

    /// @notice Fee curve of demo markets: 0.30% that ramps to 5.00% over the
    /// last 10 minutes, so the rise is visible during a short demo.
    function demoFee() public pure returns (FeeCurve.Params memory) {
        return FeeCurve.Params({baseFee: 3000, maxFee: 50_000, rampStart: 10 minutes});
    }

    function createQuestion(string calldata text, uint64 closesIn) external returns (uint256 id) {
        if (bytes(text).length == 0) revert EmptyQuestion();
        MockBinaryMarket market = new MockBinaryMarket(usdc, text, uint64(block.timestamp) + closesIn, msg.sender);
        usdc.mint(address(this), 2 * SEED);

        // SUMO pair: the factory is its only LP.
        hook.createMarket(market, demoFee(), 0.5e18);
        usdc.approve(address(hook), SEED);
        hook.deposit(market, SEED, 0);

        // Plain pair: two independent pools with a fixed fee and no hook.
        id = questions.length;
        Question storage entry = questions.push();
        entry.market = market;
        entry.creator = msg.sender;
        entry.plainYesKey = _plainKey(address(market.yesToken()));
        entry.plainNoKey = _plainKey(address(market.noToken()));
        poolManager.initialize(entry.plainYesKey, PriceMath.toSqrtPriceX96(0.5e18, _outcomeIsToken0(entry.plainYesKey)));
        poolManager.initialize(entry.plainNoKey, PriceMath.toSqrtPriceX96(0.5e18, _outcomeIsToken0(entry.plainNoKey)));

        usdc.approve(address(market), SEED / 2);
        market.split(SEED / 2);
        poolManager.unlock(abi.encode(id));

        emit QuestionCreated(id, market, msg.sender, text);
    }

    /// @dev Adds the plain pair's liquidity: each pool gets 1,000 outcome
    /// tokens and 500 USDC, the same 2,000 USDC the SUMO LP put in.
    function unlockCallback(bytes calldata data) external returns (bytes memory) {
        if (msg.sender != address(poolManager)) revert OnlyPoolManager();
        Question storage entry = questions[abi.decode(data, (uint256))];
        uint256 outcomeAmount = SEED / 2;
        uint256 usdcAmount = SEED / 4;

        entry.plainYesLiquidity = _addFullRange(entry.plainYesKey, outcomeAmount, usdcAmount);
        entry.plainNoLiquidity = _addFullRange(entry.plainNoKey, outcomeAmount, usdcAmount);

        _settle(Currency.wrap(address(usdc)));
        _settle(Currency.wrap(address(entry.market.yesToken())));
        _settle(Currency.wrap(address(entry.market.noToken())));
        return "";
    }

    function question(uint256 id) external view returns (Question memory) {
        return questions[id];
    }

    function questionCount() external view returns (uint256) {
        return questions.length;
    }

    function plainState(uint256 id) external view returns (PlainState memory state) {
        Question storage entry = questions[id];
        state.pYes = _price(entry.plainYesKey);
        state.pNo = _price(entry.plainNoKey);
        (uint256 usdcInYes, uint256 yes) = _holdings(entry.plainYesKey, entry.plainYesLiquidity);
        (uint256 usdcInNo, uint256 no) = _holdings(entry.plainNoKey, entry.plainNoLiquidity);
        state.usdc = usdcInYes + usdcInNo;
        state.yes = yes;
        state.no = no;
        state.value = state.usdc + yes * state.pYes / ONE + no * state.pNo / ONE;
    }

    function _addFullRange(PoolKey memory key, uint256 outcomeAmount, uint256 usdcAmount)
        internal
        returns (uint128 liquidity)
    {
        (uint160 sqrtPriceX96,,,) = poolManager.getSlot0(key.toId());
        bool outcomeIsToken0 = _outcomeIsToken0(key);
        int24 tickLower = TickMath.minUsableTick(TICK_SPACING);
        int24 tickUpper = TickMath.maxUsableTick(TICK_SPACING);
        liquidity = LiquidityAmounts.getLiquidityForAmounts(
            sqrtPriceX96,
            TickMath.getSqrtPriceAtTick(tickLower),
            TickMath.getSqrtPriceAtTick(tickUpper),
            outcomeIsToken0 ? outcomeAmount : usdcAmount,
            outcomeIsToken0 ? usdcAmount : outcomeAmount
        );
        poolManager.modifyLiquidity(
            key,
            ModifyLiquidityParams({
                tickLower: tickLower,
                tickUpper: tickUpper,
                liquidityDelta: int256(uint256(liquidity)),
                salt: 0
            }),
            ""
        );
    }

    function _settle(Currency currency) internal {
        int256 delta = poolManager.currencyDelta(address(this), currency);
        if (delta < 0) currency.settle(poolManager, address(this), uint256(-delta), false);
        else if (delta > 0) currency.take(poolManager, address(this), uint256(delta), false);
    }

    function _holdings(PoolKey memory key, uint128 liquidity)
        internal
        view
        returns (uint256 usdcAmount, uint256 outcomeAmount)
    {
        (uint256 amount0, uint256 amount1) = PositionMath.fullRangeAmounts(poolManager, key, address(this), liquidity);
        (outcomeAmount, usdcAmount) = _outcomeIsToken0(key) ? (amount0, amount1) : (amount1, amount0);
    }

    function _price(PoolKey memory key) internal view returns (uint256) {
        (uint160 sqrtPriceX96,,,) = poolManager.getSlot0(key.toId());
        return PriceMath.outcomePrice(sqrtPriceX96, _outcomeIsToken0(key));
    }

    function _plainKey(address outcome) internal view returns (PoolKey memory) {
        (address token0, address token1) = outcome < address(usdc) ? (outcome, address(usdc)) : (address(usdc), outcome);
        return PoolKey({
            currency0: Currency.wrap(token0),
            currency1: Currency.wrap(token1),
            fee: PLAIN_FEE,
            tickSpacing: TICK_SPACING,
            hooks: IHooks(address(0))
        });
    }

    function _outcomeIsToken0(PoolKey memory key) internal view returns (bool) {
        return Currency.unwrap(key.currency1) == address(usdc);
    }
}
