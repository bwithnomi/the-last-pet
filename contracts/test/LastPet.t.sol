// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Test} from "forge-std/Test.sol";
import {LastPet} from "../src/LastPet.sol";

/// Note: with via_ir, read time from a local variable after vm.warp; the optimizer
/// may reuse an earlier block.timestamp inside the same test function.
contract LastPetTest is Test {
    LastPet pet;
    address alice = address(0xA11CE);
    address bob = address(0xB0B);
    address mallory = address(0xBAD);

    function setUp() public {
        vm.warp(1_700_000_000);
        pet = new LastPet("Blob");
    }

    function test_BornAliveWithFullDay() public view {
        assertTrue(pet.isAlive());
        assertEq(pet.secondsLeft(), 24 hours);
    }

    function test_FeedResetsClock() public {
        vm.warp(block.timestamp + 20 hours);
        vm.prank(alice);
        pet.feed();
        assertEq(pet.secondsLeft(), 24 hours);
        assertEq(pet.lastFeeder(), alice);
        assertEq(pet.closestCall(), 4 hours);
        assertEq(pet.uniqueFeeders(), 1);
    }

    function test_PoisonTakesAnHour() public {
        vm.prank(mallory);
        pet.poison();
        assertEq(pet.secondsLeft(), 23 hours);
        assertEq(pet.poisonsBy(mallory), 1);
    }

    function test_CooldownPerWallet() public {
        vm.prank(alice);
        pet.feed();
        vm.prank(alice);
        vm.expectRevert(abi.encodeWithSelector(LastPet.CoolingDown.selector, uint64(block.timestamp + 5 minutes)));
        pet.feed();

        vm.warp(block.timestamp + 5 minutes);
        vm.prank(alice);
        pet.feed();
        assertEq(pet.feedsBy(alice), 2);
        assertEq(pet.uniqueFeeders(), 1);
    }

    function test_StarvesAfter24h_FeedBuriesInsteadOfFeeding() public {
        vm.prank(alice);
        pet.feed();
        vm.warp(block.timestamp + 24 hours);
        assertFalse(pet.isAlive());

        vm.prank(bob);
        pet.feed(); // succeeds, but only to bury it
        assertTrue(pet.buried());
        LastPet.Gravestone memory g = pet.gravestone();
        assertEq(uint8(g.cause), uint8(LastPet.Cause.Starved));
        assertEq(g.lastFeeder, alice);
        assertEq(g.killer, address(0));
        assertEq(g.lifespan, 24 hours);

        vm.prank(bob);
        vm.expectRevert(LastPet.AlreadyDead.selector);
        pet.feed();
    }

    function test_BuryOnlyAfterDeath() public {
        vm.expectRevert(LastPet.StillAlive.selector);
        pet.bury();
        vm.warp(block.timestamp + 24 hours);
        pet.bury();
        vm.expectRevert(LastPet.AlreadyDead.selector);
        pet.bury();
        vm.expectRevert(LastPet.AlreadyDead.selector);
        pet.poison();
    }

    function test_PoisonCanKill_AndNamesKiller() public {
        vm.prank(alice);
        pet.feed();
        vm.warp(block.timestamp + 23 hours + 30 minutes); // 30 minutes left
        vm.prank(mallory);
        pet.poison();
        assertTrue(pet.buried());
        assertFalse(pet.isAlive());
        LastPet.Gravestone memory g = pet.gravestone();
        assertEq(uint8(g.cause), uint8(LastPet.Cause.Poisoned));
        assertEq(g.killer, mallory);
        assertEq(g.lastFeeder, alice);
        string memory grave = pet.svg();
        assertTrue(_contains(grave, "poisoned by"));
        vm.writeFile("out/pet-poisoned.svg", grave);
    }

    function test_SwarmOfPoisonersKills() public {
        for (uint160 i = 1; i <= 24; i++) {
            vm.prank(address(i * 1000));
            pet.poison();
        }
        assertTrue(pet.buried());
        assertEq(pet.gravestone().killer, address(uint160(24 * 1000)));
    }

    function test_LeaderboardSorted() public {
        address[3] memory who = [alice, bob, mallory];
        uint256[3] memory times = [uint256(1), 3, 2];
        uint256 t = block.timestamp;
        for (uint256 k; k < 3; k++) {
            for (uint256 n; n < times[k]; n++) {
                t += 5 minutes;
                vm.warp(t);
                vm.prank(who[k]);
                pet.feed();
            }
        }
        LastPet.Entry[10] memory top = pet.topFeeders();
        assertEq(top[0].who, bob);
        assertEq(top[0].count, 3);
        assertEq(top[1].who, mallory);
        assertEq(top[2].who, alice);
        assertEq(top[3].who, address(0));
    }

    function test_LeaderboardEvictsLowest() public {
        for (uint160 i = 1; i <= 10; i++) {
            vm.prank(address(i));
            pet.feed();
        }
        vm.prank(alice);
        pet.feed();
        vm.warp(block.timestamp + 5 minutes);
        vm.prank(alice);
        pet.feed(); // 2 feeds beats everyone's 1
        LastPet.Entry[10] memory top = pet.topFeeders();
        assertEq(top[0].who, alice);
        assertEq(top[0].count, 2);
        assertEq(top[9].who, address(9)); // address(10) dropped off
    }

    function test_SvgAliveAndDead() public {
        for (uint160 i = 1; i <= 5; i++) {
            vm.prank(address(i));
            pet.feed();
        }
        vm.prank(mallory);
        pet.poison();
        string memory alive = pet.svg();
        assertGt(bytes(alive).length, 500);
        vm.writeFile("out/pet-alive.svg", alive);

        assertTrue(_contains(alive, "#9be13b")); // poison spot
        assertTrue(_contains(alive, "#7fd67a")); // sprouts from feeders

        vm.warp(pet.deadline() - 5 minutes);
        vm.prank(alice);
        pet.feed(); // close call: bandage
        string memory scarred = pet.svg();
        assertTrue(_contains(scarred, "rotate(-25 150 215)"));
        vm.writeFile("out/pet-scarred.svg", scarred);

        vm.warp(pet.deadline() - 1 hours);
        string memory hungry = pet.svg();
        assertTrue(pet.isAlive());
        assertTrue(_contains(hungry, "M165 232 h22")); // droopy eyes
        vm.writeFile("out/pet-hungry.svg", hungry);

        vm.warp(pet.deadline());
        pet.bury();
        string memory dead = pet.svg();
        vm.writeFile("out/pet-dead.svg", dead);
        assertGt(bytes(pet.imageURI()).length, bytes(dead).length);
    }

    function test_NameIsEscaped() public {
        LastPet evil = new LastPet('<script>"x"</script>');
        string memory s = evil.svg();
        assertEq(_contains(s, "<script>"), false);
    }

    function _contains(string memory hay, string memory needle) internal pure returns (bool) {
        bytes memory h = bytes(hay);
        bytes memory n = bytes(needle);
        for (uint256 i; i + n.length <= h.length; i++) {
            bool ok = true;
            for (uint256 j; j < n.length; j++) {
                if (h[i + j] != n[j]) {
                    ok = false;
                    break;
                }
            }
            if (ok) return true;
        }
        return false;
    }
}
