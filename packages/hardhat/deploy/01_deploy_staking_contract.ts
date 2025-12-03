import { HardhatRuntimeEnvironment } from "hardhat/types";
import { DeployFunction } from "hardhat-deploy/types";
import { Contract } from "ethers";

/**
 * Deploys the "BuidlGuidlBreadStaking" contract using the deployer account
 *
 * IMPORTANT: This is configured for LOCAL deployment only!
 * Requires the BuidlGuidlBread contract to be deployed first
 *
 * @param hre HardhatRuntimeEnvironment object.
 */
const deployBuidlGuidlBreadStaking: DeployFunction = async function (hre: HardhatRuntimeEnvironment) {
  const { deployer } = await hre.getNamedAccounts();
  const { deploy } = hre.deployments;

  console.log("🚀 Deploying BuidlGuidlBreadStaking to LOCAL network...");
  console.log("📍 Deployer address:", deployer);

  // Get the deployed BuidlGuidlBread contract address
  const breadDeployment = await hre.deployments.get("BuidlGuidlBread");
  const breadTokenAddress = breadDeployment.address;

  console.log("🍞 BuidlGuidlBread address:", breadTokenAddress);

  await deploy("BuidlGuidlBreadStaking", {
    from: deployer,
    // Contract constructor arguments: (breadToken_)
    args: [breadTokenAddress],
    log: true,
    autoMine: true,
  });

  // Get the deployed contract
  const stakingContract = await hre.ethers.getContract<Contract>("BuidlGuidlBreadStaking", deployer);
  console.log("✅ BuidlGuidlBreadStaking deployed successfully!");
  console.log("📜 Contract address:", await stakingContract.getAddress());

  // Display tier information
  console.log("\n🏆 Staking Tiers:");
  console.log("  🥈 Silver:  200-499 BGBRD   → 1.25x boost");
  console.log("  🥇 Gold:    500-999 BGBRD   → 1.40x boost");
  console.log("  💎 Diamond: 1,000-1,999 BGBRD → 1.60x boost");
  console.log("  👑 Legend:  2,000+ BGBRD    → 2.00x boost");
  console.log("\n⏰ Withdrawal delay: 24 hours");
};

export default deployBuidlGuidlBreadStaking;

// This ensures the staking contract is deployed after the bread contract
deployBuidlGuidlBreadStaking.tags = ["BuidlGuidlBreadStaking"];
deployBuidlGuidlBreadStaking.dependencies = ["BuidlGuidlBread"];
