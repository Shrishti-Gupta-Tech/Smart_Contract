const { expect } = require("chai");
const { ethers } = require("hardhat");

// Enum mapping helper for readability
const State = {
  Created: 0,
  Funded: 1,
  WorkSubmitted: 2,
  Disputed: 3,
  Paid: 4,
};

describe("FreelanceEscrow", function () {
  let arbiter, client, freelancer, other;
  let escrow;
  const depositAmount = ethers.parseEther("1");

  beforeEach(async () => {
    [arbiter, client, freelancer, other] = await ethers.getSigners();
    const Escrow = await ethers.getContractFactory("FreelanceEscrow", arbiter);
    escrow = await Escrow.deploy(client.address, freelancer.address);
    await escrow.waitForDeployment();
  });

  it("Happy path: deposit -> submitWork -> approvePayment", async () => {
    // Client deposits
    await expect(
      escrow.connect(client).deposit({ value: depositAmount })
    ).to.emit(escrow, "Funded").withArgs(client.address, depositAmount);

    expect(await escrow.state()).to.equal(State.Funded);

    // Freelancer submits work
    await expect(escrow.connect(freelancer).submitWork())
      .to.emit(escrow, "WorkSubmitted")
      .withArgs(freelancer.address);
    expect(await escrow.state()).to.equal(State.WorkSubmitted);

    const freelancerBalanceBefore = await ethers.provider.getBalance(
      freelancer.address
    );

    // Client approves payment
    await expect(escrow.connect(client).approvePayment())
      .to.emit(escrow, "PaymentReleased")
      .withArgs(freelancer.address, depositAmount, false);

    expect(await escrow.state()).to.equal(State.Paid);

    const freelancerBalanceAfter = await ethers.provider.getBalance(
      freelancer.address
    );
    expect(freelancerBalanceAfter - freelancerBalanceBefore).to.be.greaterThan(
      0n
    ); // gas variance tolerated; ensure payment happened
  });

  it("Negative: freelancer cannot approvePayment", async () => {
    await escrow.connect(client).deposit({ value: depositAmount });
    await escrow.connect(freelancer).submitWork();
    await expect(
      escrow.connect(freelancer).approvePayment()
    ).to.be.revertedWithCustomError(escrow, "NotAuthorized");
  });

  it("Negative: submitWork invalid state (before funding)", async () => {
    await expect(
      escrow.connect(freelancer).submitWork()
    ).to.be.revertedWithCustomError(escrow, "InvalidState");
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
    expect(clientBalanceAfter).to.be.greaterThan(clientBalanceBefore - depositAmount / 10n); // account for gas
  });

  it("Dispute: freelancer raises dispute and arbiter pays freelancer", async () => {
    const freelancerBalanceBefore = await ethers.provider.getBalance(
      freelancer.address
    );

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

    const freelancerBalanceAfter = await ethers.provider.getBalance(
      freelancer.address
    );
    expect(freelancerBalanceAfter - freelancerBalanceBefore).to.be.greaterThan(
      0n
    );
  });
});
