// SPDX-License-Identifier: MIT
pragma solidity >=0.8.24;

interface IERC20 {
    function balanceOf(address account) external view returns (uint256);
    function transfer(address to, uint256 value) external returns (bool);
}

/// @title SatoshiDAOTreasury — Immutable, token-weighted on-chain DAO treasury
/// @notice Zero owner/admin drain. Funds (ETH or SDAO) move ONLY via executed proposals passing quorum.
contract SatoshiDAOTreasury {
    IERC20 public immutable token;

    uint256 public constant MIN_PROPOSAL_THRESHOLD = 1_000 * 1e18; // 0.1% of 1M supply
    uint256 public constant QUORUM = 10_000 * 1e18;                // 1.0% of 1M supply
    uint256 public constant MIN_VOTING_DURATION = 60;              // 1 minute (testnet-friendly)
    uint256 public constant MAX_VOTING_DURATION = 7 days;

    struct Proposal {
        uint256 id;
        address proposer;
        string title;
        string descriptionURI;
        address recipient;
        uint256 ethAmount;
        uint256 tokenAmount;
        uint256 createdAt;
        uint256 deadline;
        uint256 forVotes;
        uint256 againstVotes;
        bool executed;
    }

    uint256 public proposalCount;
    mapping(uint256 => Proposal) public proposals;
    mapping(uint256 => mapping(address => bool)) public hasVoted;

    uint256 private _locked = 1;

    event TreasuryFunded(address indexed sender, uint256 ethAmount);
    event ProposalCreated(
        uint256 indexed id,
        address indexed proposer,
        string title,
        address indexed recipient,
        uint256 ethAmount,
        uint256 tokenAmount,
        uint256 deadline
    );
    event VoteCast(uint256 indexed id, address indexed voter, bool support, uint256 weight);
    event ProposalExecuted(uint256 indexed id, address indexed recipient, uint256 ethAmount, uint256 tokenAmount);

    modifier nonReentrant() {
        require(_locked == 1, "DAO: reentrant");
        _locked = 2;
        _;
        _locked = 1;
    }

    constructor(address tokenAddress) {
        require(tokenAddress != address(0), "DAO: zero token");
        token = IERC20(tokenAddress);
    }

    receive() external payable {
        emit TreasuryFunded(msg.sender, msg.value);
    }

    function propose(
        string calldata title,
        string calldata descriptionURI,
        address recipient,
        uint256 ethAmount,
        uint256 tokenAmount,
        uint256 votingDuration
    ) external returns (uint256 id) {
        require(bytes(title).length > 0 && bytes(title).length <= 140, "DAO: invalid title");
        require(token.balanceOf(msg.sender) >= MIN_PROPOSAL_THRESHOLD, "DAO: below proposal threshold");
        require(
            votingDuration >= MIN_VOTING_DURATION && votingDuration <= MAX_VOTING_DURATION,
            "DAO: invalid duration"
        );
        if (ethAmount > 0 || tokenAmount > 0) {
            require(recipient != address(0), "DAO: zero recipient");
        }

        id = ++proposalCount;
        uint256 deadline = block.timestamp + votingDuration;
        proposals[id] = Proposal({
            id: id,
            proposer: msg.sender,
            title: title,
            descriptionURI: descriptionURI,
            recipient: recipient,
            ethAmount: ethAmount,
            tokenAmount: tokenAmount,
            createdAt: block.timestamp,
            deadline: deadline,
            forVotes: 0,
            againstVotes: 0,
            executed: false
        });

        emit ProposalCreated(id, msg.sender, title, recipient, ethAmount, tokenAmount, deadline);
    }

    function vote(uint256 proposalId, bool support) external {
        Proposal storage p = proposals[proposalId];
        require(p.id != 0, "DAO: unknown proposal");
        require(block.timestamp < p.deadline, "DAO: voting closed");
        require(!hasVoted[proposalId][msg.sender], "DAO: already voted");

        uint256 weight = token.balanceOf(msg.sender);
        require(weight > 0, "DAO: no voting power");

        hasVoted[proposalId][msg.sender] = true;
        if (support) {
            p.forVotes += weight;
        } else {
            p.againstVotes += weight;
        }

        emit VoteCast(proposalId, msg.sender, support, weight);
    }

    function execute(uint256 proposalId) external nonReentrant {
        Proposal storage p = proposals[proposalId];
        require(p.id != 0, "DAO: unknown proposal");
        require(!p.executed, "DAO: already executed");
        require(block.timestamp >= p.deadline, "DAO: voting active");
        require(p.forVotes >= QUORUM, "DAO: quorum not met");
        require(p.forVotes > p.againstVotes, "DAO: proposal defeated");

        // Checks-Effects-Interactions
        p.executed = true;

        if (p.tokenAmount > 0) {
            require(token.balanceOf(address(this)) >= p.tokenAmount, "DAO: insufficient SDAO");
            require(token.transfer(p.recipient, p.tokenAmount), "DAO: token transfer failed");
        }
        if (p.ethAmount > 0) {
            require(address(this).balance >= p.ethAmount, "DAO: insufficient ETH");
            (bool ok, ) = payable(p.recipient).call{value: p.ethAmount}("");
            require(ok, "DAO: ETH transfer failed");
        }

        emit ProposalExecuted(proposalId, p.recipient, p.ethAmount, p.tokenAmount);
    }

    function getProposal(uint256 proposalId) external view returns (Proposal memory) {
        return proposals[proposalId];
    }

    function treasuryBalances() external view returns (uint256 ethBalance, uint256 tokenBalance) {
        return (address(this).balance, token.balanceOf(address(this)));
    }
}
