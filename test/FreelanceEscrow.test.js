const { expect } = require("chai");
const { ethers } = require("hardhat");

const State = { Created: 0, Funded: 1, WorkSubmitted: 2, Disputed: 3, Paid: 4 };

describe("FreelanceEscrow (root paths)", function () {
  let arbiter, client, freelancer;
  let escrow;
  const depositAmount = ethers.parseEther("1");

  beforeEach(async () => {
    [arbiter, client, freelancer] = await ethers.getSigners();
    const Escrow = await ethers.getContractFactory("FreelanceEscrow", arbiter);
    escrow = await Escrow.deploy(client.address, freelancer.address);
    await escrow.waitForDeployment();
  });

  it("Happy path: deposit -> submitWork -> approvePayment", async () => {
    await expect(escrow.connect(client).deposit({ value: depositAmount }))
      .to.emit(escrow, "Funded")
      .withArgs(client.address, depositAmount);
    expect(await escrow.state()).to.equal(State.Funded);

    await expect(escrow.connect(freelancer).submitWork())
      .to.emit(escrow, "WorkSubmitted")
      .withArgs(freelancer.address);
    expect(await escrow.state()).to.equal(State.WorkSubmitted);

    const balanceBefore = await ethers.provider.getBalance(freelancer.address);
    await expect(escrow.connect(client).approvePayment())
      .to.emit(escrow, "PaymentReleased")
      .withArgs(freelancer.address, depositAmount, false);
    expect(await escrow.state()).to.equal(State.Paid);
    const balanceAfter = await ethers.provider.getBalance(freelancer.address);
    expect(balanceAfter - balanceBefore).to.be.greaterThan(0n);
  });

  it("Negative: freelancer cannot approvePayment (generic revert)", async () => {
    await escrow.connect(client).deposit({ value: depositAmount });
    await escrow.connect(freelancer).submitWork();
    await expect(escrow.connect(freelancer).approvePayment()).to.be.reverted; // custom error not matched without plugin
  });

  it("Negative: submitWork invalid state (before funding)", async () => {
    await expect(escrow.connect(freelancer).submitWork()).to.be.reverted; // InvalidState custom error
  });

  it("Dispute: client raises dispute and arbiter refunds client", async () => {
    const clientBalanceBefore = await ethers.provider.getBalance(client.address);
    await escrow.connect(client).deposit({ value: depositAmount });
    await expect(escrow.connect(client).raiseDispute())
      .to.emit(escrow, "Disputed")
      .withArgs(client.address, State.Disputed);
    expect(await escrow.state()).to.equal(State.Disputed);

    await expect(escrow.connect(arbiter).resolveDispute(false))
      .to.emit(escrow, "Refunded")
      .withArgs(client.address, depositAmount, true)
      .and.to.emit(escrow, "DisputeResolved")
      .withArgs(arbiter.address, client.address, depositAmount, false);

    expect(await escrow.state()).to.equal(State.Paid);
    const clientBalanceAfter = await ethers.provider.getBalance(client.address);
    expect(clientBalanceAfter).to.be.greaterThan(clientBalanceBefore - depositAmount / 10n);
  });

  it("Dispute: freelancer raises dispute and arbiter pays freelancer", async () => {
    const freelancerBalanceBefore = await ethers.provider.getBalance(freelancer.address);
    await escrow.connect(client).deposit({ value: depositAmount });
    await escrow.connect(freelancer).submitWork();
    await expect(escrow.connect(freelancer).raiseDispute())
      .to.emit(escrow, "Disputed")
      .withArgs(freelancer.address, State.Disputed);

    await expect(escrow.connect(arbiter).resolveDispute(true))
      .to.emit(escrow, "PaymentReleased")
      .withArgs(freelancer.address, depositAmount, true)
      .and.to.emit(escrow, "DisputeResolved")
      .withArgs(arbiter.address, freelancer.address, depositAmount, true);

    expect(await escrow.state()).to.equal(State.Paid);
    const freelancerBalanceAfter = await ethers.provider.getBalance(freelancer.address);
    expect(freelancerBalanceAfter - freelancerBalanceBefore).to.be.greaterThan(0n);
  });
});
