// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

/**
 * @title FreelanceEscrow
 * @notice A decentralized 3-party escrow between a Client, a Freelancer and an Arbiter (contract owner).
 *         Funds flow only under explicit client approval or arbiter dispute resolution.
 * @dev State machine ensures valid progression; all monetary outcomes settled via approvePayment or resolveDispute.
 */
contract FreelanceEscrow {
	// --- Types ---
	enum State { Created, Funded, WorkSubmitted, Disputed, Paid }

	// --- Immutable / constant parties ---
	address public immutable arbiter;   // owner deployer
	address public immutable client;
	address public immutable freelancer;

	// --- Storage ---
	State public state;                 // current lifecycle state
	uint256 public depositAmount;       // locked funds (single deposit scenario)
	bool public disputeRaisedByClient;  // track who raised dispute (for off-chain analytics)
	bool public disputeRaisedByFreelancer;
	address public beneficiary;         // final recipient (client or freelancer) after settlement

	// --- Events ---
	event Funded(address indexed client, uint256 amount);
	event WorkSubmitted(address indexed freelancer);
	event Disputed(address indexed raisedBy, State previousState);
	event PaymentReleased(address indexed to, uint256 amount, bool viaDispute);
	event Refunded(address indexed to, uint256 amount, bool viaDispute);
	event DisputeResolved(address indexed arbiter, address indexed recipient, uint256 amount, bool paidToFreelancer);

	// --- Errors ---
	error NotAuthorized();
	error InvalidState(State expected, State current);
	error AlreadyFunded();
	error NothingToResolve();
	error InvalidDepositAmount();

	// --- Constructor ---
	constructor(address _client, address _freelancer) {
		require(_client != address(0) && _freelancer != address(0), "Zero address");
		arbiter = msg.sender;
		client = _client;
		freelancer = _freelancer;
		state = State.Created;
	}

	// --- Modifiers ---
	modifier onlyClient() { if (msg.sender != client) revert NotAuthorized(); _; }
	modifier onlyFreelancer() { if (msg.sender != freelancer) revert NotAuthorized(); _; }
	modifier onlyArbiter() { if (msg.sender != arbiter) revert NotAuthorized(); _; }

	// --- Public API ---

	/// @notice Client funds the escrow exactly once.
	function deposit() external payable onlyClient {
		if (state != State.Created) revert InvalidState(State.Created, state);
		if (depositAmount != 0) revert AlreadyFunded();
		if (msg.value == 0) revert InvalidDepositAmount();
		depositAmount = msg.value;
		state = State.Funded;
		emit Funded(msg.sender, msg.value);
	}

	/// @notice Freelancer marks work as submitted.
	function submitWork() external onlyFreelancer {
		if (state != State.Funded) revert InvalidState(State.Funded, state);
		state = State.WorkSubmitted;
		emit WorkSubmitted(msg.sender);
	}

	/// @notice Client approves payment -> funds transferred to freelancer.
	function approvePayment() external onlyClient {
		if (state != State.WorkSubmitted) revert InvalidState(State.WorkSubmitted, state);
		_payFreelancer(false); // not via dispute
	}

	/// @notice Either client or freelancer raises a dispute when funded or work submitted.
	function raiseDispute() external {
		if (state != State.Funded && state != State.WorkSubmitted) {
			revert InvalidState(State.Funded, state); // generic message referencing one allowed state
		}
		if (msg.sender != client && msg.sender != freelancer) revert NotAuthorized();
		state = State.Disputed;
		if (msg.sender == client) disputeRaisedByClient = true; else disputeRaisedByFreelancer = true;
		emit Disputed(msg.sender, state);
	}

	/// @notice Arbiter decides outcome of dispute: pay freelancer or refund client.
	/// @param payFreelancer true to release funds to freelancer, false to refund client.
	function resolveDispute(bool payFreelancer) external onlyArbiter {
		if (state != State.Disputed) revert InvalidState(State.Disputed, state);
		if (depositAmount == 0) revert NothingToResolve();
		if (payFreelancer) {
			_payFreelancer(true);
			emit DisputeResolved(msg.sender, freelancer, depositAmount, true);
		} else {
			_refundClient(true);
			emit DisputeResolved(msg.sender, client, depositAmount, false);
		}
	}

	// --- Internal settlement helpers ---
	function _payFreelancer(bool viaDispute) internal {
		uint256 amount = depositAmount;
		depositAmount = 0; // prevent re-entrancy on value
		beneficiary = freelancer;
		state = State.Paid;
		(bool ok,) = payable(freelancer).call{ value: amount }("");
		require(ok, "Transfer failed");
		emit PaymentReleased(freelancer, amount, viaDispute);
	}

	function _refundClient(bool viaDispute) internal {
		uint256 amount = depositAmount;
		depositAmount = 0;
		beneficiary = client;
		state = State.Paid; // terminal state
		(bool ok,) = payable(client).call{ value: amount }("");
		require(ok, "Transfer failed");
		emit Refunded(client, amount, viaDispute);
	}
}
