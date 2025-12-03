import { HardhatRuntimeEnvironment } from "hardhat/types";
import { DeployFunction } from "hardhat-deploy/types";
import { Contract } from "ethers";

/**
 * Deploys the "BuidlGuidlBread" contract using the deployer account
 *
 * IMPORTANT: This is configured for LOCAL deployment only!
 * The contract requires 3 addresses: owner, batchMinter, and pauseAddress
 * For local testing, we use the deployer address for all three roles
 *
 * @param hre HardhatRuntimeEnvironment object.
 */
const deployBuidlGuidlBread: DeployFunction = async function (hre: HardhatRuntimeEnvironment) {
  const { deployer } = await hre.getNamedAccounts();
  const { deploy } = hre.deployments;

  console.log("🚀 Deploying BuidlGuidlBread to LOCAL network...");
  console.log("📍 Deployer address:", deployer);

  // For local testing, use deployer for all three roles
  const initialOwner = deployer;
  const batchMinterAddress = deployer;
  const pauseAddress = deployer;

  await deploy("BuidlGuidlBread", {
    from: deployer,
    // Contract constructor arguments: (initialOwner, batchMinterAddress_, pauseAddress_)
    args: [initialOwner, batchMinterAddress, pauseAddress],
    log: true,
    // autoMine: makes deployment faster on local networks
    autoMine: true,
  });

  // Get the deployed contract to interact with it
  const breadContract = await hre.ethers.getContract<Contract>("BuidlGuidlBread", deployer);
  console.log("✅ BuidlGuidlBread deployed successfully!");
  console.log("📜 Contract address:", await breadContract.getAddress());
  console.log("👑 Owner:", initialOwner);
  console.log("🍞 Batch Minter:", batchMinterAddress);
  console.log("⏸️  Pause Address:", pauseAddress);

  // Show the batch mint limit
  const batchMintLimit = await breadContract.batchMintLimit();
  console.log("📊 Batch Mint Limit:", hre.ethers.formatEther(batchMintLimit), "BGBRD");
};

export default deployBuidlGuidlBread;

// Tags for selective deployment
deployBuidlGuidlBread.tags = ["BuidlGuidlBread"];
