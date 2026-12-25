// SPDX-License-Identifier: AGPL-3.0-only
pragma solidity ^0.8.20;

import {Token} from "./Token.sol";

/// @notice a contract that names another, so its address depends on that one's
contract Sale {
    Token public immutable token;

    constructor(Token saleToken) {
        token = saleToken;
    }
}
