// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

/// @title Ballot — Merkle-proof weighted voting with quorum
contract Ballot {
    struct Proposal {
        string description;
        uint256 forVotes;
        uint256 againstVotes;
        uint256 abstainVotes;
        uint256 startTime;
        uint256 endTime;
        bool executed;
    }

    address public admin;
    bytes32 public voterRoot; // Merkle root of (voter, weight)
    uint256 public quorumBps; // e.g. 4000 = 40%
    uint256 public totalWeight;

    uint256 public proposalCount;
    mapping(uint256 => Proposal) public proposals;
    mapping(uint256 => mapping(address => bool)) public hasVoted;

    event ProposalCreated(uint256 indexed id, string description, uint256 start, uint256 end);
    event Voted(uint256 indexed id, address indexed voter, uint8 support, uint256 weight);
    event ProposalExecuted(uint256 indexed id, bool passed);
    event VoterRootSet(bytes32 root, uint256 totalWeight);

    modifier onlyAdmin() { require(msg.sender == admin, "not admin"); _; }

    constructor(bytes32 _root, uint256 _totalWeight, uint256 _quorumBps) {
        require(_root != bytes32(0), "zero root");
        require(_totalWeight > 0, "zero weight");
        require(_quorumBps > 0 && _quorumBps <= 10000, "invalid quorum");
        admin = msg.sender;
        voterRoot = _root;
        totalWeight = _totalWeight;
        quorumBps = _quorumBps;
    }

    function createProposal(string calldata _desc, uint256 _duration) external onlyAdmin returns (uint256 id) {
        require(bytes(_desc).length > 0, "empty desc");
        require(_duration >= 1 hours, "too short");

        id = proposalCount++;
        proposals[id] = Proposal(_desc, 0, 0, 0, block.timestamp, block.timestamp + _duration, false);
        emit ProposalCreated(id, _desc, block.timestamp, block.timestamp + _duration);
    }

    /// @param _support 0=against, 1=for, 2=abstain
    function vote(uint256 _id, uint8 _support, uint256 _weight, bytes32[] calldata _proof) external {
        Proposal storage p = proposals[_id];
        require(p.startTime > 0, "no proposal");
        require(block.timestamp >= p.startTime && block.timestamp < p.endTime, "not active");
        require(!hasVoted[_id][msg.sender], "already voted");
        require(_support <= 2, "invalid support");

        // Verify Merkle proof
        bytes32 leaf = keccak256(bytes.concat(keccak256(abi.encode(msg.sender, _weight))));
        require(_verify(_proof, voterRoot, leaf), "invalid proof");

        hasVoted[_id][msg.sender] = true;

        if (_support == 0) p.againstVotes += _weight;
        else if (_support == 1) p.forVotes += _weight;
        else p.abstainVotes += _weight;

        emit Voted(_id, msg.sender, _support, _weight);
    }

    function execute(uint256 _id) external {
        Proposal storage p = proposals[_id];
        require(p.startTime > 0, "no proposal");
        require(block.timestamp >= p.endTime, "still active");
        require(!p.executed, "already executed");

        p.executed = true;
        uint256 totalVoted = p.forVotes + p.againstVotes + p.abstainVotes;
        bool quorumMet = (totalVoted * 10000) / totalWeight >= quorumBps;
        bool passed = quorumMet && p.forVotes > p.againstVotes;

        emit ProposalExecuted(_id, passed);
    }

    function setVoterRoot(bytes32 _root, uint256 _totalWeight) external onlyAdmin {
        require(_root != bytes32(0), "zero root");
        require(_totalWeight > 0, "zero weight");
        voterRoot = _root;
        totalWeight = _totalWeight;
        emit VoterRootSet(_root, _totalWeight);
    }

    function hasPassed(uint256 _id) external view returns (bool) {
        Proposal storage p = proposals[_id];
        uint256 totalVoted = p.forVotes + p.againstVotes + p.abstainVotes;
        if (totalVoted == 0) return false;
        bool quorumMet = (totalVoted * 10000) / totalWeight >= quorumBps;
        return quorumMet && p.forVotes > p.againstVotes;
    }

    function _verify(bytes32[] calldata proof, bytes32 root, bytes32 leaf) internal pure returns (bool) {
        bytes32 hash = leaf;
        for (uint256 i; i < proof.length; i++) {
            hash = hash < proof[i]
                ? keccak256(abi.encodePacked(hash, proof[i]))
                : keccak256(abi.encodePacked(proof[i], hash));
        }
        return hash == root;
    }
}
