// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Script, console2} from "forge-std/Script.sol";
import {OrbitalMath} from "../src/coprocessors/OrbitalMath.sol";
import {TickEngine} from "../src/coprocessors/TickEngine.sol";
import {BasketSolver} from "../src/coprocessors/BasketSolver.sol";
import {InsuranceVault} from "../src/InsuranceVault.sol";
import {KOAMMFactory} from "../src/KOAMMFactory.sol";
import {KOAMMRouter} from "../src/KOAMMRouter.sol";

contract DeployKOAMM is Script {
    function run()
        external
        returns (
            OrbitalMath orbitalMath,
            TickEngine tickEngine,
            BasketSolver basketSolver,
            InsuranceVault insuranceVault,
            KOAMMFactory factory,
            KOAMMRouter router
        )
    {
        uint256 deployerPrivateKey = vm.envUint("DEPLOYER_PRIVATE_KEY");
        address deployer = vm.addr(deployerPrivateKey);

        address deployOwner = vm.envOr("DEPLOY_OWNER", deployer);
        address insuranceOwner = vm.envOr("INSURANCE_VAULT_OWNER", deployOwner);
        address factoryOwner = vm.envOr("FACTORY_OWNER", deployOwner);
        address orbitalMathAddr = vm.envOr("KOAMM_ORBITAL_MATH", address(0));
        address tickEngineAddr = vm.envOr("KOAMM_TICK_ENGINE", address(0));
        address basketSolverAddr = vm.envOr("KOAMM_BASKET_SOLVER", address(0));

        vm.startBroadcast(deployerPrivateKey);

        if (orbitalMathAddr == address(0)) {
            orbitalMath = new OrbitalMath();
            orbitalMathAddr = address(orbitalMath);
        } else {
            orbitalMath = OrbitalMath(orbitalMathAddr);
        }

        if (tickEngineAddr == address(0)) {
            tickEngine = new TickEngine();
            tickEngineAddr = address(tickEngine);
        } else {
            tickEngine = TickEngine(tickEngineAddr);
        }

        if (basketSolverAddr == address(0)) {
            basketSolver = new BasketSolver();
            basketSolverAddr = address(basketSolver);
        } else {
            basketSolver = BasketSolver(basketSolverAddr);
        }

        insuranceVault = new InsuranceVault(insuranceOwner);
        factory =
            new KOAMMFactory(factoryOwner, orbitalMathAddr, tickEngineAddr, basketSolverAddr, address(insuranceVault));
        router = new KOAMMRouter();

        vm.stopBroadcast();

        console2.log("deployer", deployer);
        console2.log("deployOwner", deployOwner);
        console2.log("insuranceVault", address(insuranceVault));
        console2.log("factory", address(factory));
        console2.log("router", address(router));
        console2.log("orbitalMath", address(orbitalMath));
        console2.log("tickEngine", address(tickEngine));
        console2.log("basketSolver", address(basketSolver));
    }
}
