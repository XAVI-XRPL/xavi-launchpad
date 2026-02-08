const hre = require("hardhat");

async function main() {
  console.log("🚀 XAVI LAUNCHPAD — ONE-CLICK AI AGENT DEPLOYMENT");
  console.log("==================================================\n");

  const [deployer] = await hre.ethers.getSigners();
  const balanceBefore = await hre.ethers.provider.getBalance(deployer.address);
  console.log("Deployer:", deployer.address);
  console.log("Balance:", hre.ethers.formatEther(balanceBefore), "XRP\n");

  // Contract addresses on XRPL EVM (lowercase for checksum conversion)
  const WALLET_FACTORY = hre.ethers.getAddress("0x63048d819c86f7baf619e8918534275c5dc36f59");
  const IDENTITY_REGISTRY = hre.ethers.getAddress("0x54a1b3f2d71e3ac47e3c5a51655c6a15b4a962dc");
  const SENTINEL_REQUESTS = hre.ethers.getAddress("0x4fb5c8ca58abb09fd3f62ce038938a188053571f"); 
  const RLUSD = hre.ethers.getAddress("0x6b906eaf5858c2b7f7d4c77ecb4112745b38afeb");

  console.log("Dependencies:");
  console.log("   WalletFactory:", WALLET_FACTORY);
  console.log("   IdentityRegistry:", IDENTITY_REGISTRY);
  console.log("   SentinelRequests:", SENTINEL_REQUESTS);
  console.log("   RLUSD:", RLUSD);
  console.log("");

  // Deploy XaviLaunchpad
  console.log("📋 Deploying XaviLaunchpad...");
  const XaviLaunchpad = await hre.ethers.getContractFactory("XaviLaunchpad");
  const launchpad = await XaviLaunchpad.deploy(
    WALLET_FACTORY,
    IDENTITY_REGISTRY,
    SENTINEL_REQUESTS,
    RLUSD
  );
  await launchpad.waitForDeployment();
  const launchpadAddr = await launchpad.getAddress();
  
  console.log("✅ XaviLaunchpad deployed to:", launchpadAddr);
  console.log("   VERSION:", await launchpad.VERSION());
  console.log("   Base Fee:", hre.ethers.formatEther(await launchpad.baseFee()), "XRP");
  console.log("   Premium Fee:", hre.ethers.formatEther(await launchpad.premiumFee()), "XRP");
  
  const limits = await launchpad.defaultLimits();
  console.log("   Default Limits:");
  console.log("      Per-Tx:", hre.ethers.formatEther(limits.perTx), "XRP");
  console.log("      Daily:", hre.ethers.formatEther(limits.daily), "XRP");

  // Calculate gas used
  const balanceAfter = await hre.ethers.provider.getBalance(deployer.address);
  const gasUsed = hre.ethers.formatEther(balanceBefore - balanceAfter);
  
  console.log("\n==================================================");
  console.log("🚀 XAVI LAUNCHPAD DEPLOYED!");
  console.log("==================================================");
  console.log("Contract:", launchpadAddr);
  console.log("Gas used:", gasUsed, "XRP");
  console.log("Remaining:", hre.ethers.formatEther(balanceAfter), "XRP");
  console.log("");
  console.log("Explorer:", `https://explorer.xrplevm.org/address/${launchpadAddr}`);
  console.log("");
  console.log("Features:");
  console.log("   ✅ One-click AI agent deployment");
  console.log("   ✅ Deploys XaviWallet + ERC-8004 Identity + Sentinel Audit");
  console.log("   ✅ Standard tier (25 XRP) + Premium tier (50 XRP)");
  console.log("   ✅ On-chain agent card JSON generation");
  console.log("   ✅ RLUSD payment support");
}

main()
  .then(() => process.exit(0))
  .catch((error) => {
    console.error(error);
    process.exit(1);
  });
