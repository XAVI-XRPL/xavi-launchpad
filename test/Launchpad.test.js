const { expect } = require("chai");
const { ethers } = require("hardhat");

describe("XaviLaunchpad", function () {
  let launchpad;
  let mockWalletFactory;
  let mockIdentityRegistry;
  let mockSentinelRequests;
  let mockRLUSD;
  let owner, user1, user2, agent1, agent2;

  const BASE_FEE = ethers.parseEther("25");
  const PREMIUM_FEE = ethers.parseEther("50");
  const IDENTITY_FEE = ethers.parseEther("0.5");
  const AUDIT_FEE = ethers.parseEther("0.1");

  beforeEach(async function () {
    [owner, user1, user2, agent1, agent2] = await ethers.getSigners();

    // Deploy mock WalletFactory
    const MockWalletFactory = await ethers.getContractFactory("MockWalletFactory");
    mockWalletFactory = await MockWalletFactory.deploy();
    await mockWalletFactory.waitForDeployment();

    // Deploy mock IdentityRegistry
    const MockIdentityRegistry = await ethers.getContractFactory("MockIdentityRegistry");
    mockIdentityRegistry = await MockIdentityRegistry.deploy();
    await mockIdentityRegistry.waitForDeployment();

    // Deploy mock SentinelRequests
    const MockSentinelRequests = await ethers.getContractFactory("MockSentinelRequests");
    mockSentinelRequests = await MockSentinelRequests.deploy();
    await mockSentinelRequests.waitForDeployment();

    // Deploy mock RLUSD
    const MockRLUSD = await ethers.getContractFactory("MockRLUSD");
    mockRLUSD = await MockRLUSD.deploy();
    await mockRLUSD.waitForDeployment();

    // Deploy Launchpad
    const XaviLaunchpad = await ethers.getContractFactory("XaviLaunchpad");
    launchpad = await XaviLaunchpad.deploy(
      await mockWalletFactory.getAddress(),
      await mockIdentityRegistry.getAddress(),
      await mockSentinelRequests.getAddress(),
      await mockRLUSD.getAddress()
    );
    await launchpad.waitForDeployment();
  });

  describe("Deployment", function () {
    it("Should set the right owner", async function () {
      expect(await launchpad.owner()).to.equal(owner.address);
    });

    it("Should set correct base fee", async function () {
      expect(await launchpad.baseFee()).to.equal(BASE_FEE);
    });

    it("Should set correct premium fee", async function () {
      expect(await launchpad.premiumFee()).to.equal(PREMIUM_FEE);
    });

    it("Should set correct default limits", async function () {
      const limits = await launchpad.defaultLimits();
      expect(limits.perTx).to.equal(ethers.parseEther("10"));
      expect(limits.daily).to.equal(ethers.parseEther("50"));
    });

    it("Should revert with zero address for walletFactory", async function () {
      const XaviLaunchpad = await ethers.getContractFactory("XaviLaunchpad");
      await expect(
        XaviLaunchpad.deploy(
          ethers.ZeroAddress,
          await mockIdentityRegistry.getAddress(),
          await mockSentinelRequests.getAddress(),
          await mockRLUSD.getAddress()
        )
      ).to.be.revertedWithCustomError(XaviLaunchpad, "InvalidAddress");
    });
  });

  describe("Launch Agent", function () {
    const name = "TestAgent";
    const description = "A test AI agent";
    const capabilities = ["trading", "analysis"];
    const domain = "test.agent";

    it("Should launch agent with standard tier", async function () {
      const tx = await launchpad.connect(user1).launchAgent(
        agent1.address,
        name,
        description,
        capabilities,
        domain,
        { value: BASE_FEE }
      );

      const receipt = await tx.wait();
      expect(await launchpad.totalLaunchCount()).to.equal(1);
      expect(await launchpad.agentExists(agent1.address)).to.be.true;

      const launch = await launchpad.getLaunchDetails(1);
      expect(launch.owner).to.equal(user1.address);
      expect(launch.agentAddress).to.equal(agent1.address);
      expect(launch.premiumTier).to.be.false;
    });

    it("Should launch agent with premium tier", async function () {
      await launchpad.connect(user1).launchAgent(
        agent1.address,
        name,
        description,
        capabilities,
        domain,
        { value: PREMIUM_FEE }
      );

      const launch = await launchpad.getLaunchDetails(1);
      expect(launch.premiumTier).to.be.true;
    });

    it("Should revert with insufficient fee", async function () {
      await expect(
        launchpad.connect(user1).launchAgent(
          agent1.address,
          name,
          description,
          capabilities,
          domain,
          { value: ethers.parseEther("10") }
        )
      ).to.be.revertedWithCustomError(launchpad, "InsufficientFee");
    });

    it("Should revert for duplicate agent", async function () {
      await launchpad.connect(user1).launchAgent(
        agent1.address,
        name,
        description,
        capabilities,
        domain,
        { value: BASE_FEE }
      );

      await expect(
        launchpad.connect(user2).launchAgent(
          agent1.address,
          "Another Agent",
          description,
          capabilities,
          domain,
          { value: BASE_FEE }
        )
      ).to.be.revertedWithCustomError(launchpad, "AgentAlreadyExists");
    });

    it("Should revert for zero address agent", async function () {
      await expect(
        launchpad.connect(user1).launchAgent(
          ethers.ZeroAddress,
          name,
          description,
          capabilities,
          domain,
          { value: BASE_FEE }
        )
      ).to.be.revertedWithCustomError(launchpad, "InvalidAddress");
    });

    it("Should revert for name too long", async function () {
      const longName = "a".repeat(101);
      await expect(
        launchpad.connect(user1).launchAgent(
          agent1.address,
          longName,
          description,
          capabilities,
          domain,
          { value: BASE_FEE }
        )
      ).to.be.revertedWithCustomError(launchpad, "NameTooLong");
    });

    it("Should revert for description too long", async function () {
      const longDesc = "a".repeat(501);
      await expect(
        launchpad.connect(user1).launchAgent(
          agent1.address,
          name,
          longDesc,
          capabilities,
          domain,
          { value: BASE_FEE }
        )
      ).to.be.revertedWithCustomError(launchpad, "DescriptionTooLong");
    });

    it("Should emit AgentLaunched event", async function () {
      await expect(
        launchpad.connect(user1).launchAgent(
          agent1.address,
          name,
          description,
          capabilities,
          domain,
          { value: BASE_FEE }
        )
      ).to.emit(launchpad, "AgentLaunched");
    });
  });

  describe("View Functions", function () {
    beforeEach(async function () {
      await launchpad.connect(user1).launchAgent(
        agent1.address,
        "Agent1",
        "First agent",
        ["trading"],
        "agent1.domain",
        { value: BASE_FEE }
      );
      await launchpad.connect(user1).launchAgent(
        agent2.address,
        "Agent2",
        "Second agent",
        ["analysis"],
        "agent2.domain",
        { value: PREMIUM_FEE }
      );
    });

    it("Should return launched agents for owner", async function () {
      const launches = await launchpad.getLaunchedAgents(user1.address);
      expect(launches.length).to.equal(2);
      expect(launches[0]).to.equal(1);
      expect(launches[1]).to.equal(2);
    });

    it("Should return correct total launches", async function () {
      expect(await launchpad.totalLaunches()).to.equal(2);
    });

    it("Should return all launches", async function () {
      const allLaunches = await launchpad.getAllLaunches();
      expect(allLaunches.length).to.equal(2);
    });
  });

  describe("Admin Functions", function () {
    it("Should set default limits", async function () {
      await launchpad.setDefaultLimits(
        ethers.parseEther("20"),
        ethers.parseEther("100")
      );
      const limits = await launchpad.defaultLimits();
      expect(limits.perTx).to.equal(ethers.parseEther("20"));
      expect(limits.daily).to.equal(ethers.parseEther("100"));
    });

    it("Should set fees", async function () {
      await launchpad.setBaseFee(ethers.parseEther("30"));
      expect(await launchpad.baseFee()).to.equal(ethers.parseEther("30"));
    });

    it("Should withdraw fees", async function () {
      await launchpad.connect(user1).launchAgent(
        agent1.address,
        "Test",
        "Test",
        [],
        "test",
        { value: BASE_FEE }
      );

      const balanceBefore = await ethers.provider.getBalance(owner.address);
      await launchpad.withdrawFees(owner.address);
      const balanceAfter = await ethers.provider.getBalance(owner.address);
      expect(balanceAfter).to.be.greaterThan(balanceBefore);
    });

    it("Should pause and unpause", async function () {
      await launchpad.pause();
      await expect(
        launchpad.connect(user1).launchAgent(
          agent1.address,
          "Test",
          "Test",
          [],
          "test",
          { value: BASE_FEE }
        )
      ).to.be.reverted;

      await launchpad.unpause();
      await launchpad.connect(user1).launchAgent(
        agent1.address,
        "Test",
        "Test",
        [],
        "test",
        { value: BASE_FEE }
      );
    });

    it("Should revert renounceOwnership", async function () {
      await expect(launchpad.renounceOwnership()).to.be.revertedWith(
        "Cannot renounce ownership"
      );
    });

    it("Should only allow owner to set limits", async function () {
      await expect(
        launchpad.connect(user1).setDefaultLimits(
          ethers.parseEther("20"),
          ethers.parseEther("100")
        )
      ).to.be.reverted;
    });
  });
});
