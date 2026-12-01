// Mirrors contracts/src/libraries/PriceMath.sol.
const ONE = 10n ** 18n;
const Q192 = 2n ** 192n;

function sqrt(value: bigint): bigint {
  if (value < 2n) return value;
  let x = value;
  let y = (x + 1n) / 2n;
  while (y < x) {
    x = y;
    y = (x + value / x) / 2n;
  }
  return x;
}

/** sqrtPriceX96 for an outcome price (18 decimals) in a pool. */
export function toSqrtPriceX96(price: bigint, outcomeIsToken0: boolean): bigint {
  const ratio = outcomeIsToken0 ? price : (ONE * ONE) / price;
  return sqrt((ratio * Q192) / ONE);
}
