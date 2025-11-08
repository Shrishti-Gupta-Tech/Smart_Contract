// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

contract FreelanceEscrow {
    enum State { Created, Funded, WorkSubmitted, Disputed, Paid }

    address public immutable arbiter;
    address public immutable client;
    address public immutable freelancer;

    State public state;
    uint256 public depositAmount;
    bool public disputeRaisedByClient;
    bool public disputeRaisedByFreelancer;
    address public beneficiary;

    event Funded(address indexed client, uint256 amount);
    event WorkSubmitted(address indexed freelancer);
    event Disputed(address indexed raisedBy, State previousState);
    event PaymentReleased(address indexed to, uint256 amount, bool viaDispute);
    event Refunded(address indexed to, uint256 amount, bool viaDispute);
    event DisputeResolved(address indexed arbiter, address indexed recipient, uint256 amount, bool paidToFreelancer);

    error NotAuthorized();
    error InvalidState(State expected, State current);
    error AlreadyFunded();
    error NothingToResolve();
    error InvalidDepositAmount();

    constructor(address _client, address _freelancer) {
        require(_client != address(0) && _freelancer != address(0), "Zero address");
        arbiter = msg.sender;
        client = _client;
        freelancer = _freelancer;
        state = State.Created;
    }

    modifier onlyClient() { if (msg.sender != client) revert NotAuthorized(); _; }
    modifier onlyFreelancer() { if (msg.sender != freelancer) revert NotAuthorized(); _; }
    modifier onlyArbiter() { if (msg.sender != arbiter) revert NotAuthorized(); _; }

    function deposit() external payable onlyClient {
        if (state != State.Created) revert InvalidState(State.Created, state);
        if (depositAmount != 0) revert AlreadyFunded();
        if (msg.value == 0) revert InvalidDepositAmount();
        depositAmount = msg.value;
        state = State.Funded;
        emit Funded(msg.sender, msg.value);
    }

    function submitWork() external onlyFreelancer {
        if (state != State.Funded) revert InvalidState(State.Funded, state);
        state = State.WorkSubmitted;
        emit WorkSubmitted(msg.sender);
    }

    function approvePayment() external onlyClient {
        if (state != State.WorkSubmitted) revert InvalidState(State.WorkSubmitted, state);
        _payFreelancer(false);
    }

    function raiseDispute() external {
        if (state != State.Funded && state != State.WorkSubmitted) {
            revert InvalidState(State.Funded, state);
        }
        if (msg.sender != client && msg.sender != freelancer) revert NotAuthorized();
        state = State.Disputed;
        if (msg.sender == client) disputeRaisedByClient = true; else disputeRaisedByFreelancer = true;
        emit Disputed(msg.sender, state);
    }

    function resolveDispute(bool payFreelancer) external onlyArbiter {
        if (state != State.Disputed) revert InvalidState(State.Disputed, state);
        if (depositAmount == 0) revert NothingToResolve();
        uint256 amount = depositAmount;
        if (payFreelancer) {
            emit DisputeResolved(msg.sender, freelancer, amount, true);
            _payFreelancer(true);
        } else {
            emit DisputeResolved(msg.sender, client, amount, false);
            _refundClient(true);
        }
    }

    function _payFreelancer(bool viaDispute) internal {
        uint256 amount = depositAmount;
        depositAmount = 0;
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
        state = State.Paid;
        (bool ok,) = payable(client).call{ value: amount }("");
        require(ok, "Transfer failed");
        emit Refunded(client, amount, viaDispute);
    }
}
