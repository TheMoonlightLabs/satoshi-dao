// SPDX-License-Identifier: MIT
pragma solidity >=0.8.24;

interface IERC20 {
    function balanceOf(address account) external view returns (uint256);
    function transfer(address to, uint256 value) external returns (bool);
    function transferFrom(address from, address to, uint256 value) external returns (bool);
}

/// @title SatoshiSwapPool — Immutable, Zero-Admin Constant-Product AMM (ETH <-> $SDAO)
/// @notice Permissionless x*y=k liquidity pool on Base Sepolia. Zero owner, zero pause, 0.3% LP fee retained in pool.
contract SatoshiSwapPool {
    IERC20 public immutable token;
    uint256 public reserveEth;
    uint256 public reserveToken;
    uint256 private _locked = 1;

    event LiquidityAdded(address indexed provider, uint256 ethAmount, uint256 tokenAmount);
    event SwapEthForToken(address indexed trader, uint256 ethIn, uint256 tokenOut);
    event SwapTokenForEth(address indexed trader, uint256 tokenIn, uint256 ethOut);

    modifier nonReentrant() {
        require(_locked == 1, "AMM: reentrant");
        _locked = 2;
        _;
        _locked = 1;
    }

    constructor(address tokenAddress) {
        require(tokenAddress != address(0), "AMM: zero token");
        token = IERC20(tokenAddress);
    }

    /// @notice Seed or add liquidity (ETH + SDAO) to the immutable pool.
    function addLiquidity(uint256 tokenAmount) external payable nonReentrant {
        require(msg.value > 0 && tokenAmount > 0, "AMM: zero liquidity");
        require(token.transferFrom(msg.sender, address(this), tokenAmount), "AMM: transferFrom failed");
        reserveEth += msg.value;
        reserveToken += tokenAmount;
        emit LiquidityAdded(msg.sender, msg.value, tokenAmount);
    }

    /// @notice Permissionlessly swap Base Sepolia ETH for $SDAO (0.3% fee).
    function swapEthForSdao(uint256 minTokenOut) external payable nonReentrant returns (uint256 tokenOut) {
        require(msg.value > 0, "AMM: zero eth");
        require(reserveEth > 0 && reserveToken > 0, "AMM: empty pool");
        uint256 ethInWithFee = msg.value * 997;
        tokenOut = (ethInWithFee * reserveToken) / (reserveEth * 1000 + ethInWithFee);
        require(tokenOut >= minTokenOut && tokenOut > 0, "AMM: slippage");
        reserveEth += msg.value;
        reserveToken -= tokenOut;
        require(token.transfer(msg.sender, tokenOut), "AMM: transfer failed");
        emit SwapEthForToken(msg.sender, msg.value, tokenOut);
    }

    /// @notice Permissionlessly swap $SDAO for Base Sepolia ETH (0.3% fee).
    function swapSdaoForEth(uint256 tokenIn, uint256 minEthOut) external nonReentrant returns (uint256 ethOut) {
        require(tokenIn > 0, "AMM: zero token");
        require(reserveEth > 0 && reserveToken > 0, "AMM: empty pool");
        uint256 tokenInWithFee = tokenIn * 997;
        ethOut = (tokenInWithFee * reserveEth) / (reserveToken * 1000 + tokenInWithFee);
        require(ethOut >= minEthOut && ethOut > 0, "AMM: slippage");
        require(token.transferFrom(msg.sender, address(this), tokenIn), "AMM: transferFrom failed");
        reserveToken += tokenIn;
        reserveEth -= ethOut;
        (bool ok, ) = payable(msg.sender).call{value: ethOut}("");
        require(ok, "AMM: eth transfer failed");
        emit SwapTokenForEth(msg.sender, tokenIn, ethOut);
    }

    function getReserves() external view returns (uint256 ethReserve, uint256 sdaoReserve) {
        return (reserveEth, reserveToken);
    }
}
