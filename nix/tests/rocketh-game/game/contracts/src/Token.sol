// SPDX-License-Identifier: AGPL-3.0-only
pragma solidity ^0.8.20;

/// @notice what the fixture's setup call changes: who may mint
contract Token {
    address public immutable owner;
    address public minter;

    constructor(address initialOwner) {
        owner = initialOwner;
    }

    function setMinter(address newMinter) external {
        require(msg.sender == owner, "NOT_OWNER");
        minter = newMinter;
    }
}
