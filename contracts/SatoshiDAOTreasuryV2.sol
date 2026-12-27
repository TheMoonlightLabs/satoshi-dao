// SPDX-License-Identifier: MIT
pragma solidity >=0.8.24;

interface IERC20 {
    function balanceOf(address account) external view returns (uint256);
    function transfer(address to, uint256 value) external returns (bool);
    function transferFrom(address from, address to, uint256 value) external returns (bool);
}

/// @title SatoshiDAOTreasuryV2 — Escrow-Locked Token-Weighted DAO Treasury
/// @notice Fixes V1 spot-balanceOf double-voting flaw (credited to @viper, issue #1).
///         Voters must stake SDAO into escrow; voting locks staked tokens until proposal.deadline,
///         making transfer-and-re-vote and flash-loan governance attacks mathematically impossible.
///         Treasury disbursements can NEVER spend escrowed voter stakes.
contract SatoshiDAOTreasuryV2 {
    IERC20 public immutable token;

    uint256 public constant MIN_PROPOSAL_THRESHOLD = 1_000 * 1e18;
    uint256 public constant QUORUM = 10_000 * 1e18;
    uint256 public constant MIN_VOTING_DURATION = 60;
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

    // Escrow-locked voting state
    uint256 public totalStaked;
    mapping(address => uint256) public stakedBalance;
    mapping(address => uint256) public unlockTime;

    uint256 private _locked = 1;

    event TreasuryFunded(address indexed sender, uint256 ethAmount);
    event Staked(address indexed voter, uint256 amount, uint256 newBalance);
    event Unstaked(address indexed voter, uint256 amount, uint256 newBalance);
    event ProposalCreated(
        uint256 indexed id,
        address indexed proposer,
        string title,
        address indexed recipient,
        uint256 ethAmount,
        uint256 tokenAmount,
        uint256 deadline
    );
    event VoteCast(uint256 indexed id, address indexed voter, bool support, uint256 weight, uint256 lockedUntil);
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

    /// @notice Stake SDAO into voting escrow (requires prior ERC-20 approve).
    function stake(uint256 amount) external nonReentrant {
        require(amount > 0, "DAO: zero stake");
        require(token.transferFrom(msg.sender, address(this), amount), "DAO: stake transfer failed");
        stakedBalance[msg.sender] += amount;
        totalStaked += amount;
        emit Staked(msg.sender, amount, stakedBalance[msg.sender]);
    }

    /// @notice Unstake SDAO after all voted proposal deadlines have passed.
    function unstake(uint256 amount) external nonReentrant {
        require(amount > 0, "DAO: zero unstake");
        require(block.timestamp >= unlockTime[msg.sender], "DAO: stake locked until deadline");
        require(stakedBalance[msg.sender] >= amount, "DAO: insufficient stake");
        unchecked {
            stakedBalance[msg.sender] -= amount;
            totalStaked -= amount;
        }
        require(token.transfer(msg.sender, amount), "DAO: unstake transfer failed");
        emit Unstaked(msg.sender, amount, stakedBalance[msg.sender]);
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
        require(stakedBalance[msg.sender] >= MIN_PROPOSAL_THRESHOLD, "DAO: below staked threshold");
        require(
            votingDuration >= MIN_VOTING_DURATION && votingDuration <= MAX_VOTING_DURATION,
            "DAO: invalid duration"
        );
        if (ethAmount > 0 || tokenAmount > 0) {
            require(recipient != address(0), "DAO: zero recipient");
        }

        id = ++proposalCount;
        uint256 deadline = block.timestamp + votingDuration;
        if (deadline > unlockTime[msg.sender]) {
            unlockTime[msg.sender] = deadline;
        }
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

    /// @notice Vote using escrowed stakedBalance; locks stake until proposal.deadline.
    function vote(uint256 proposalId, bool support) external {
        Proposal storage p = proposals[proposalId];
        require(p.id != 0, "DAO: unknown proposal");
        require(block.timestamp < p.deadline, "DAO: voting closed");
        require(!hasVoted[proposalId][msg.sender], "DAO: already voted");

        uint256 weight = stakedBalance[msg.sender];
        require(weight > 0, "DAO: no staked voting power");

        hasVoted[proposalId][msg.sender] = true;
        if (p.deadline > unlockTime[msg.sender]) {
            unlockTime[msg.sender] = p.deadline;
        }

        if (support) {
            p.forVotes += weight;
        } else {
            p.againstVotes += weight;
        }

        emit VoteCast(proposalId, msg.sender, support, weight, unlockTime[msg.sender]);
    }

    function execute(uint256 proposalId) external nonReentrant {
        Proposal storage p = proposals[proposalId];
        require(p.id != 0, "DAO: unknown proposal");
        require(!p.executed, "DAO: already executed");
        require(block.timestamp >= p.deadline, "DAO: voting active");
        require(p.forVotes >= QUORUM, "DAO: quorum not met");
        require(p.forVotes > p.againstVotes, "DAO: proposal defeated");

        p.executed = true;

        if (p.tokenAmount > 0) {
            uint256 availableTreasury = token.balanceOf(address(this)) - totalStaked;
            require(availableTreasury >= p.tokenAmount, "DAO: insufficient treasury SDAO");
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

    /// @notice Returns available treasury ETH and SDAO (strictly excluding escrowed voter stakes).
    function treasuryBalances() external view returns (uint256 ethBalance, uint256 availableSdao, uint256 stakedSdao) {
        uint256 totalBal = token.balanceOf(address(this));
        return (address(this).balance, totalBal - totalStaked, totalStaked);
    }
}
