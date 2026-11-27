// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import "forge-std/Test.sol";
import {BSHLPToken} from "../src/tokens/BSHLPToken.sol";

contract BSHLPTokenTest is Test {
    BSHLPToken token;
    address owner = address(1);
    address minter = address(2);
    address user = address(3);
    bytes32 poolId = keccak256("pool1");
    uint24 binId = 8388608;

    function setUp() public {
        vm.prank(owner);
        token = new BSHLPToken(owner);
        vm.prank(owner);
        token.addMinter(minter);
    }

    function test_mint() public {
        vm.prank(minter);
        token.mint(user, poolId, binId, 1000);

        uint256 tokenId = token.getTokenId(poolId, binId);
        assertEq(token.balanceOf(user, tokenId), 1000);
        assertEq(token.totalSupply(tokenId), 1000);
    }

    function test_burn() public {
        vm.prank(minter);
        token.mint(user, poolId, binId, 1000);

        vm.prank(minter);
        token.burn(user, poolId, binId, 400);

        uint256 tokenId = token.getTokenId(poolId, binId);
        assertEq(token.balanceOf(user, tokenId), 600);
        assertEq(token.totalSupply(tokenId), 600);
    }

    function test_nonMinterCannotMint() public {
        vm.prank(user);
        vm.expectRevert(BSHLPToken.NotMinter.selector);
        token.mint(user, poolId, binId, 1000);
    }

    function test_transfer() public {
        vm.prank(minter);
        token.mint(user, poolId, binId, 1000);

        uint256 tokenId = token.getTokenId(poolId, binId);

        vm.prank(user);
        token.safeTransferFrom(user, address(4), tokenId, 300, "");

        assertEq(token.balanceOf(user, tokenId), 700);
        assertEq(token.balanceOf(address(4), tokenId), 300);
    }

    function test_approvalForAll() public {
        vm.prank(minter);
        token.mint(user, poolId, binId, 1000);

        uint256 tokenId = token.getTokenId(poolId, binId);

        vm.prank(user);
        token.setApprovalForAll(address(4), true);

        vm.prank(address(4));
        token.safeTransferFrom(user, address(5), tokenId, 200, "");

        assertEq(token.balanceOf(user, tokenId), 800);
        assertEq(token.balanceOf(address(5), tokenId), 200);
    }

    function test_onlyOwnerCanAddMinter() public {
        vm.prank(user);
        vm.expectRevert(BSHLPToken.NotOwner.selector);
        token.addMinter(address(4));
    }

    function test_burnExceedsBalance_reverts() public {
        vm.prank(minter);
        token.mint(user, poolId, binId, 1000);

        vm.prank(minter);
        vm.expectRevert(BSHLPToken.InsufficientBalance.selector);
        token.burn(user, poolId, binId, 2000);
    }
}
