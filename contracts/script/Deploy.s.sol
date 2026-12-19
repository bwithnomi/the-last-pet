// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Script, console} from "forge-std/Script.sol";
import {LastPet} from "../src/LastPet.sol";

/// forge script script/Deploy.s.sol --rpc-url base_sepolia --account deployer --broadcast
contract Deploy is Script {
    function run() external {
        string memory name = vm.envOr("PET_NAME", string("Blob"));
        vm.startBroadcast();
        LastPet pet = new LastPet(name);
        vm.stopBroadcast();
        console.log("The Last Pet lives at", address(pet));
    }
}
