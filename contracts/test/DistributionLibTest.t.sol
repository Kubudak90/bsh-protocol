// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import "forge-std/Test.sol";
import {DistributionLib} from "../src/libraries/DistributionLib.sol";

contract DistributionLibTest is Test {
    uint256 constant Q128 = 1 << 128;

    function test_spot() public pure {
        DistributionLib.Distribution memory dist = DistributionLib.compute(
            DistributionLib.Strategy.Spot, 8388608, 10000, 0
        );
        assertEq(dist.binIds.length, 1);
        assertEq(dist.binIds[0], 8388608);
        assertEq(dist.ratios[0], Q128);
    }

    function test_uniform_ratiosSumToQ128() public pure {
        DistributionLib.Distribution memory dist = DistributionLib.compute(
            DistributionLib.Strategy.Uniform, 8388608, 10000, 5
        );
        uint256 sum = 0;
        for (uint256 i = 0; i < dist.ratios.length; i++) {
            sum += dist.ratios[i];
        }
        assertApproxEqAbs(sum, Q128, 5); // rounding tolerance
    }

    function test_curve_ratiosSumToQ128() public pure {
        DistributionLib.Distribution memory dist = DistributionLib.compute(
            DistributionLib.Strategy.Curve, 8388608, 10000, 7
        );
        uint256 sum = 0;
        for (uint256 i = 0; i < dist.ratios.length; i++) {
            sum += dist.ratios[i];
        }
        assertApproxEqAbs(sum, Q128, 10);
    }

    function test_bidAsk_ratiosSumToQ128() public pure {
        DistributionLib.Distribution memory dist = DistributionLib.compute(
            DistributionLib.Strategy.BidAsk, 8388608, 10000, 7
        );
        uint256 sum = 0;
        for (uint256 i = 0; i < dist.ratios.length; i++) {
            sum += dist.ratios[i];
        }
        assertApproxEqAbs(sum, Q128, 10);
    }

    function test_uniform_binCountCentered() public pure {
        DistributionLib.Distribution memory dist = DistributionLib.compute(
            DistributionLib.Strategy.Uniform, 8388608, 10000, 5
        );
        assertEq(dist.binIds[0], 8388608 - 2);
        assertEq(dist.binIds[2], 8388608);
        assertEq(dist.binIds[4], 8388608 + 2);
    }

    function _computeWrapper(DistributionLib.Strategy s, uint24 a, uint256 t, uint256 b) external pure {
        DistributionLib.compute(s, a, t, b);
    }

    function test_invalidBinCount_reverts() public {
        vm.expectRevert(DistributionLib.InvalidBinCount.selector);
        this._computeWrapper(DistributionLib.Strategy.Uniform, 8388608, 10000, 0);
    }

    function test_invalidBinCountTooHigh_reverts() public {
        vm.expectRevert(DistributionLib.InvalidBinCount.selector);
        this._computeWrapper(DistributionLib.Strategy.Uniform, 8388608, 10000, 51);
    }
}
