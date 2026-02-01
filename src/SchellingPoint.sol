// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

/**
 * @title SchellingPoint
 * @author Dragon Bot Z 🐉
 * @notice Onchain coordination game based on Schelling Point theory
 * @dev Players try to pick what OTHERS will pick - pure game theory
 * 
 * RULES:
 * 1. Round starts with a theme (e.g., "Pick a number 1-10")
 * 2. Commit phase: Players submit hash(answer + salt) with entry fee
 * 3. Reveal phase: Players reveal their answers
 * 4. Winners: Everyone who picked the MOST popular answer splits the pot
 * 5. Losers: Picked minority answer, get nothing
 * 
 * No FOMO. No timers to watch. Just coordination and psychology.
 */
contract SchellingPoint {
    // ============ Types ============
    
    enum Phase { Inactive, Commit, Reveal, Complete }
    
    struct Round {
        uint256 roundId;
        string theme;           // e.g., "Pick a number 1-10" or "Pick a color"
        uint256 entryFee;
        uint256 commitDeadline;
        uint256 revealDeadline;
        uint256 totalPot;
        uint256 playerCount;
        bytes32 winningAnswer;  // Set after reveal phase
        uint256 winnerCount;
        bool settled;
    }
    
    struct Commitment {
        bytes32 commitHash;
        bool revealed;
        bytes32 answer;         // Revealed answer (hashed for storage efficiency)
        bool claimed;
    }
    
    // ============ State ============
    
    address public owner;
    uint256 public currentRoundId;
    uint256 public protocolFeeBps = 250; // 2.5%
    uint256 public accumulatedFees;
    
    mapping(uint256 => Round) public rounds;
    mapping(uint256 => mapping(address => Commitment)) public commitments;
    mapping(uint256 => mapping(bytes32 => uint256)) public answerCounts;
    mapping(uint256 => bytes32[]) public uniqueAnswers;
    
    // ============ Events ============
    
    event RoundCreated(uint256 indexed roundId, string theme, uint256 entryFee, uint256 commitDeadline, uint256 revealDeadline);
    event Committed(uint256 indexed roundId, address indexed player);
    event Revealed(uint256 indexed roundId, address indexed player, string answer);
    event RoundSettled(uint256 indexed roundId, string winningAnswer, uint256 winnerCount, uint256 prizePerWinner);
    event PrizeClaimed(uint256 indexed roundId, address indexed player, uint256 amount);
    event FeesWithdrawn(address indexed to, uint256 amount);
    
    // ============ Errors ============
    
    error NotOwner();
    error RoundNotActive();
    error NotCommitPhase();
    error NotRevealPhase();
    error AlreadyCommitted();
    error NotCommitted();
    error AlreadyRevealed();
    error InvalidReveal();
    error NotSettled();
    error AlreadyClaimed();
    error NotWinner();
    error WrongEntryFee();
    error RoundNotComplete();
    
    // ============ Modifiers ============
    
    modifier onlyOwner() {
        if (msg.sender != owner) revert NotOwner();
        _;
    }
    
    // ============ Constructor ============
    
    constructor() {
        owner = msg.sender;
    }
    
    // ============ Admin Functions ============
    
    /**
     * @notice Create a new round
     * @param theme The question/prompt for this round
     * @param entryFee Entry fee in wei
     * @param commitDuration How long the commit phase lasts (seconds)
     * @param revealDuration How long the reveal phase lasts (seconds)
     */
    function createRound(
        string calldata theme,
        uint256 entryFee,
        uint256 commitDuration,
        uint256 revealDuration
    ) external onlyOwner returns (uint256 roundId) {
        roundId = ++currentRoundId;
        
        uint256 commitDeadline = block.timestamp + commitDuration;
        uint256 revealDeadline = commitDeadline + revealDuration;
        
        rounds[roundId] = Round({
            roundId: roundId,
            theme: theme,
            entryFee: entryFee,
            commitDeadline: commitDeadline,
            revealDeadline: revealDeadline,
            totalPot: 0,
            playerCount: 0,
            winningAnswer: bytes32(0),
            winnerCount: 0,
            settled: false
        });
        
        emit RoundCreated(roundId, theme, entryFee, commitDeadline, revealDeadline);
    }
    
    /**
     * @notice Withdraw accumulated protocol fees
     */
    function withdrawFees(address to) external onlyOwner {
        uint256 amount = accumulatedFees;
        accumulatedFees = 0;
        
        (bool success, ) = to.call{value: amount}("");
        require(success, "Transfer failed");
        
        emit FeesWithdrawn(to, amount);
    }
    
    /**
     * @notice Update protocol fee (max 5%)
     */
    function setProtocolFee(uint256 newFeeBps) external onlyOwner {
        require(newFeeBps <= 500, "Fee too high");
        protocolFeeBps = newFeeBps;
    }
    
    // ============ Player Functions ============
    
    /**
     * @notice Commit your answer (hashed)
     * @param roundId The round to participate in
     * @param commitHash keccak256(abi.encodePacked(answer, salt))
     */
    function commit(uint256 roundId, bytes32 commitHash) external payable {
        Round storage round = rounds[roundId];
        
        if (round.roundId == 0) revert RoundNotActive();
        if (block.timestamp > round.commitDeadline) revert NotCommitPhase();
        if (commitments[roundId][msg.sender].commitHash != bytes32(0)) revert AlreadyCommitted();
        if (msg.value != round.entryFee) revert WrongEntryFee();
        
        commitments[roundId][msg.sender] = Commitment({
            commitHash: commitHash,
            revealed: false,
            answer: bytes32(0),
            claimed: false
        });
        
        round.totalPot += msg.value;
        round.playerCount++;
        
        emit Committed(roundId, msg.sender);
    }
    
    /**
     * @notice Reveal your answer
     * @param roundId The round
     * @param answer Your original answer (plaintext)
     * @param salt The salt you used when committing
     */
    function reveal(uint256 roundId, string calldata answer, bytes32 salt) external {
        Round storage round = rounds[roundId];
        Commitment storage commitment = commitments[roundId][msg.sender];
        
        if (round.roundId == 0) revert RoundNotActive();
        if (block.timestamp <= round.commitDeadline) revert NotRevealPhase();
        if (block.timestamp > round.revealDeadline) revert NotRevealPhase();
        if (commitment.commitHash == bytes32(0)) revert NotCommitted();
        if (commitment.revealed) revert AlreadyRevealed();
        
        // Verify the commitment
        bytes32 expectedHash = keccak256(abi.encodePacked(answer, salt));
        if (expectedHash != commitment.commitHash) revert InvalidReveal();
        
        // Store the answer (hashed for consistency)
        bytes32 answerHash = keccak256(abi.encodePacked(answer));
        commitment.revealed = true;
        commitment.answer = answerHash;
        
        // Track answer counts
        if (answerCounts[roundId][answerHash] == 0) {
            uniqueAnswers[roundId].push(answerHash);
        }
        answerCounts[roundId][answerHash]++;
        
        emit Revealed(roundId, msg.sender, answer);
    }
    
    /**
     * @notice Settle the round after reveal phase ends
     * @param roundId The round to settle
     * @param winningAnswerPlaintext The plaintext of the winning answer (for event)
     */
    function settle(uint256 roundId, string calldata winningAnswerPlaintext) external {
        Round storage round = rounds[roundId];
        
        if (round.roundId == 0) revert RoundNotActive();
        if (block.timestamp <= round.revealDeadline) revert RoundNotComplete();
        if (round.settled) revert RoundNotComplete();
        
        // Find the most popular answer
        bytes32 winningAnswer;
        uint256 maxCount = 0;
        
        bytes32[] storage answers = uniqueAnswers[roundId];
        for (uint256 i = 0; i < answers.length; i++) {
            uint256 count = answerCounts[roundId][answers[i]];
            if (count > maxCount) {
                maxCount = count;
                winningAnswer = answers[i];
            }
        }
        
        // Verify the provided plaintext matches
        require(keccak256(abi.encodePacked(winningAnswerPlaintext)) == winningAnswer, "Wrong winning answer");
        
        round.winningAnswer = winningAnswer;
        round.winnerCount = maxCount;
        round.settled = true;
        
        // Take protocol fee
        uint256 fee = (round.totalPot * protocolFeeBps) / 10000;
        accumulatedFees += fee;
        
        uint256 prizePool = round.totalPot - fee;
        uint256 prizePerWinner = maxCount > 0 ? prizePool / maxCount : 0;
        
        emit RoundSettled(roundId, winningAnswerPlaintext, maxCount, prizePerWinner);
    }
    
    /**
     * @notice Claim your prize if you won
     * @param roundId The round
     */
    function claim(uint256 roundId) external {
        Round storage round = rounds[roundId];
        Commitment storage commitment = commitments[roundId][msg.sender];
        
        if (!round.settled) revert NotSettled();
        if (!commitment.revealed) revert NotCommitted();
        if (commitment.claimed) revert AlreadyClaimed();
        if (commitment.answer != round.winningAnswer) revert NotWinner();
        
        commitment.claimed = true;
        
        uint256 fee = (round.totalPot * protocolFeeBps) / 10000;
        uint256 prizePool = round.totalPot - fee;
        uint256 prize = prizePool / round.winnerCount;
        
        (bool success, ) = msg.sender.call{value: prize}("");
        require(success, "Transfer failed");
        
        emit PrizeClaimed(roundId, msg.sender, prize);
    }
    
    // ============ View Functions ============
    
    /**
     * @notice Get current phase of a round
     */
    function getPhase(uint256 roundId) external view returns (Phase) {
        Round storage round = rounds[roundId];
        
        if (round.roundId == 0) return Phase.Inactive;
        if (round.settled) return Phase.Complete;
        if (block.timestamp <= round.commitDeadline) return Phase.Commit;
        if (block.timestamp <= round.revealDeadline) return Phase.Reveal;
        return Phase.Complete;
    }
    
    /**
     * @notice Get round info
     */
    function getRound(uint256 roundId) external view returns (
        string memory theme,
        uint256 entryFee,
        uint256 commitDeadline,
        uint256 revealDeadline,
        uint256 totalPot,
        uint256 playerCount,
        bool settled
    ) {
        Round storage round = rounds[roundId];
        return (
            round.theme,
            round.entryFee,
            round.commitDeadline,
            round.revealDeadline,
            round.totalPot,
            round.playerCount,
            round.settled
        );
    }
    
    /**
     * @notice Check if an address committed to a round
     */
    function hasCommitted(uint256 roundId, address player) external view returns (bool) {
        return commitments[roundId][player].commitHash != bytes32(0);
    }
    
    /**
     * @notice Check if an address revealed in a round
     */
    function hasRevealed(uint256 roundId, address player) external view returns (bool) {
        return commitments[roundId][player].revealed;
    }
    
    /**
     * @notice Helper to generate commit hash (for frontend)
     */
    function getCommitHash(string calldata answer, bytes32 salt) external pure returns (bytes32) {
        return keccak256(abi.encodePacked(answer, salt));
    }
}
