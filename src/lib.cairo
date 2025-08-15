use starknet::ContractAddress;
use starknet::storage::*;
use starknet::get_caller_address;

#[starknet::interface]
pub trait IPredictionMarket<TContractState> {
    fn add_bet(ref self: TContractState, description: felt252);
    fn place_bet(ref self: TContractState, bet_id: u64, up: bool);
    fn resolve_bet(ref self: TContractState, bet_id: u64, up_wins: bool);
    fn claim_reward(ref self: TContractState, bet_id: u64);
    fn get_bet(self: @TContractState, bet_id: u64) -> felt252;
    fn get_up_betters(self: @TContractState, bet_id: u64) -> Array<ContractAddress>;
    fn get_down_betters(self: @TContractState, bet_id: u64) -> Array<ContractAddress>;
}



#[starknet::contract]
pub mod PredictionMarket {
    use starknet::ContractAddress;
    use starknet::storage::*;
    use starknet::get_caller_address;

    #[storage]
    pub struct Storage {
        admin: ContractAddress,
        bet_count: u64,
        bet_descriptions: Map<u64, felt252>,
        bet_status: Map<u64, u8>, // 0 = open, 1 = resolved
        bet_result: Map<u64, u8>, // 0 = down, 1 = up
        up_bets: Map<(u64, usize), ContractAddress>,
        up_bets_len: Map<u64, usize>,
        down_bets: Map<(u64, usize), ContractAddress>,
        down_bets_len: Map<u64, usize>,
        has_bet: Map<(u64, ContractAddress), bool>,
        has_claimed: Map<(u64, ContractAddress), bool>,
    }

    #[event]
    #[derive(Drop, starknet::Event)]
    pub enum Event {
        BetAdded: BetAdded,
        BetPlaced: BetPlaced,
        BetResolved: BetResolved,
        RewardClaimed: RewardClaimed,
    }

    #[derive(Drop, starknet::Event)]
    pub struct BetAdded {
        bet_id: u64,
        description: felt252,
    }
    #[derive(Drop, starknet::Event)]
    pub struct BetPlaced {
        bet_id: u64,
        user: ContractAddress,
        up: bool,
    }
    #[derive(Drop, starknet::Event)]
    pub struct BetResolved {
        bet_id: u64,
        up_wins: bool,
    }
    #[derive(Drop, starknet::Event)]
    pub struct RewardClaimed {
        bet_id: u64,
        user: ContractAddress,
        amount: u128,
    }

    #[abi(embed_v0)]
    pub impl PredictionMarketImpl of super::IPredictionMarket<ContractState> {
        fn add_bet(ref self: ContractState, description: felt252) {
            let caller = get_caller_address();
            assert!(caller == self.admin.read(), "Only admin");
            let bet_id = self.bet_count.read();
            self.bet_descriptions.entry(bet_id).write(description);
            self.bet_status.entry(bet_id).write(0);
            self.up_bets_len.entry(bet_id).write(0);
            self.down_bets_len.entry(bet_id).write(0);
            self.bet_count.write(bet_id + 1);
            self.emit(Event::BetAdded(BetAdded { bet_id, description }));
        }
        fn place_bet(ref self: ContractState, bet_id: u64, up: bool) {
            let caller = get_caller_address();
            assert!(self.bet_status.entry(bet_id).read() == 0, "Bet closed");
            assert!(!self.has_bet.entry((bet_id, caller)).read(), "Already bet");
            self.has_bet.entry((bet_id, caller)).write(true);
            if up {
                let len = self.up_bets_len.entry(bet_id).read();
                self.up_bets.entry((bet_id, len)).write(caller);
                self.up_bets_len.entry(bet_id).write(len + 1);
            } else {
                let len = self.down_bets_len.entry(bet_id).read();
                self.down_bets.entry((bet_id, len)).write(caller);
                self.down_bets_len.entry(bet_id).write(len + 1);
            }
            self.emit(Event::BetPlaced(BetPlaced { bet_id, user: caller, up }));
        }
        fn resolve_bet(ref self: ContractState, bet_id: u64, up_wins: bool) {
            let caller = get_caller_address();
            assert!(caller == self.admin.read(), "Only admin");
            assert!(self.bet_status.entry(bet_id).read() == 0, "Already resolved");
            self.bet_status.entry(bet_id).write(1);
            self.bet_result.entry(bet_id).write(if up_wins { 1 } else { 0 });
            self.emit(Event::BetResolved(BetResolved { bet_id, up_wins }));
        }
        fn claim_reward(ref self: ContractState, bet_id: u64) {
            let caller = get_caller_address();
            assert!(self.bet_status.entry(bet_id).read() == 1, "Not resolved");
            assert!(!self.has_claimed.entry((bet_id, caller)).read(), "Already claimed");
            let up_wins = self.bet_result.entry(bet_id).read() == 1;
            let winners_len = if up_wins {
                self.up_bets_len.entry(bet_id).read()
            } else {
                self.down_bets_len.entry(bet_id).read()
            };
            let mut is_winner = false;
            let mut i: usize = 0;
            while i < winners_len {
                let winner = if up_wins {
                    self.up_bets.entry((bet_id, i)).read()
                } else {
                    self.down_bets.entry((bet_id, i)).read()
                };
                if winner == caller {
                    is_winner = true;
                }
                i += 1;
            }
            assert!(is_winner, "Not a winner");
            self.has_claimed.entry((bet_id, caller)).write(true);
            // Payout logic placeholder: In real contract, transfer tokens here
            let amount: u128 = 1; // Dummy value
            self.emit(Event::RewardClaimed(RewardClaimed { bet_id, user: caller, amount }));
        }
        fn get_bet(self: @ContractState, bet_id: u64) -> felt252 {
            self.bet_descriptions.entry(bet_id).read()
        }

        fn get_up_betters(self: @ContractState, bet_id: u64) -> Array<ContractAddress> {
            let len = self.up_bets_len.entry(bet_id).read();
            let mut betters = ArrayTrait::new();
            let mut i: usize = 0;
            while i < len {
                let addr = self.up_bets.entry((bet_id, i)).read();
                betters.append(addr);
                i += 1;
            }
            betters
        }

        fn get_down_betters(self: @ContractState, bet_id: u64) -> Array<ContractAddress> {
            let len = self.down_bets_len.entry(bet_id).read();
            let mut betters = ArrayTrait::new();
            let mut i: usize = 0;
            while i < len {
                let addr = self.down_bets.entry((bet_id, i)).read();
                betters.append(addr);
                i += 1;
            }
            betters
        }
    }

    #[constructor]
    fn constructor(ref self: ContractState, admin: ContractAddress) {
        self.admin.write(admin);
        self.bet_count.write(0);
    }
}
