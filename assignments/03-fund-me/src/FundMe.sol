// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

/// @title FundMe
/// @notice A minimal crowdfunding contract: anyone can contribute ETH above
///         a minimum amount, and only the owner can withdraw the balance.
/// @dev The contract keeps two records of contributions, because each answers
///      a question the other cannot:
///      - a mapping from funder to total amount, for O(1) lookups;
///      - an array of funder addresses, so every record can be found and
///        reset when the owner withdraws (mappings cannot be iterated).
contract FundMe {
    /// @notice Thrown when a contribution is below the minimum.
    /// @param sent The amount that was sent, in wei.
    /// @param minimum The smallest accepted contribution, in wei.
    error FundMe__BelowMinimumContribution(uint256 sent, uint256 minimum);

    /// @notice Thrown when someone other than the owner tries to withdraw.
    /// @param caller The account that attempted the withdrawal.
    error FundMe__NotOwner(address caller);

    /// @notice Thrown when sending the balance to the owner fails.
    error FundMe__WithdrawFailed();

    /// @notice Emitted when an account funds the contract.
    /// @param funder The contributing account.
    /// @param amount The amount contributed in this call, in wei.
    event Funded(address indexed funder, uint256 amount);

    /// @notice Emitted when the owner withdraws the full balance.
    /// @param owner The owner receiving the funds.
    /// @param amount The amount withdrawn, in wei.
    event Withdrawn(address indexed owner, uint256 amount);

    /// @notice The smallest accepted contribution: 0.01 ETH.
    /// @dev `constant` values are baked into the bytecode, so reading them
    ///      costs no storage access. A minimum keeps dust contributions —
    ///      which would still cost a storage slot and an array entry — out.
    uint256 public constant MINIMUM_CONTRIBUTION = 0.01 ether;

    /// @dev The deployer, and the only account allowed to withdraw.
    ///      `immutable` is set once in the constructor and then read from
    ///      bytecode, which is cheaper than a storage read on every check.
    address private immutable i_owner;

    /// @dev Total wei contributed by each funder in the current round.
    mapping(address funder => uint256 amount) private s_addressToAmountFunded;

    /// @dev Every funder of the current round, each listed exactly once.
    ///      Needed to reset the mapping on withdrawal.
    address[] private s_funders;

    /// @notice Deploys the contract and records the deployer as owner.
    constructor() {
        i_owner = msg.sender;
    }

    /// @notice Contributes ETH to the contract.
    /// @dev `payable` allows the call to carry ETH, available as `msg.value`.
    ///      The funder is added to the array only on their first
    ///      contribution of the round; repeat contributions just increase
    ///      their recorded total, so the array never holds duplicates and
    ///      the withdrawal reset loop stays as short as possible.
    function fund() public payable {
        if (msg.value < MINIMUM_CONTRIBUTION) {
            revert FundMe__BelowMinimumContribution(msg.value, MINIMUM_CONTRIBUTION);
        }
        if (s_addressToAmountFunded[msg.sender] == 0) {
            s_funders.push(msg.sender);
        }
        s_addressToAmountFunded[msg.sender] += msg.value;
        emit Funded(msg.sender, msg.value);
    }

    /// @notice Withdraws the entire balance to the owner and resets records.
    /// @dev Follows checks-effects-interactions: access is checked first,
    ///      all state is reset next, and the external ETH transfer happens
    ///      last. Resetting before sending means a re-entrant call during
    ///      the transfer would find empty records and a zero balance.
    function withdraw() external {
        if (msg.sender != i_owner) {
            revert FundMe__NotOwner(msg.sender);
        }

        uint256 amount = address(this).balance;

        // Effects: clear every funder record for the next funding round.
        uint256 fundersLength = s_funders.length;
        for (uint256 i = 0; i < fundersLength; i++) {
            s_addressToAmountFunded[s_funders[i]] = 0;
        }
        delete s_funders;

        // Interaction: `call` forwards all remaining gas and returns a
        // success flag instead of reverting, so failure is handled
        // explicitly. It is preferred over `transfer`/`send`, whose fixed
        // 2,300 gas stipend can break when the receiver is a contract.
        (bool success,) = i_owner.call{value: amount}("");
        if (!success) {
            revert FundMe__WithdrawFailed();
        }
        emit Withdrawn(i_owner, amount);
    }

    /// @notice Routes plain ETH transfers (empty calldata) into {fund}.
    /// @dev Without this, sending ETH directly to the contract address
    ///      would revert. Routing through {fund} means plain transfers get
    ///      the same minimum check and bookkeeping as explicit calls.
    receive() external payable {
        fund();
    }

    /// @notice Routes calls with unknown calldata into {fund}.
    /// @dev A transfer that carries data but matches no function lands here
    ///      instead of reverting, and is treated as a contribution.
    fallback() external payable {
        fund();
    }

    /// @notice Returns how much an address has funded in the current round.
    /// @param funder The address to look up.
    /// @return The total wei that address has contributed since the last
    ///         withdrawal.
    function getAddressToAmountFunded(address funder) external view returns (uint256) {
        return s_addressToAmountFunded[funder];
    }

    /// @notice Returns the funder at a position in the funders list.
    /// @param index Position in the list, starting at 0.
    /// @return The funder address stored at `index`.
    function getFunder(uint256 index) external view returns (address) {
        return s_funders[index];
    }

    /// @notice Returns how many distinct funders the current round has.
    /// @return The length of the funders list.
    function getFundersCount() external view returns (uint256) {
        return s_funders.length;
    }

    /// @notice Returns the contract owner.
    /// @return The deployer address, the only account that can withdraw.
    function getOwner() external view returns (address) {
        return i_owner;
    }
}
