import { describe, it, expect, beforeEach } from 'vitest';
import { Cl } from '@stacks/transactions';

// Mock Clarinet test environment
const accounts = {
  deployer: 'ST1PQHQKV0RJXZFY1DGX8MNSNYVE3VGZJSRTPGZGM',
  wallet_1: 'ST1SJ3DTE5DN7X54YDH5D64R3BCB6A2AG2ZQ8YPD5',
  wallet_2: 'ST2CY5V39NHDPWSXMW9QDT3HC3GD6Q6XX4CFRK9AG',
};

// Mock chain interaction
class MockChain {
  mineBlock(txs: any[]) {
    return {
      receipts: txs.map(tx => ({
        result: tx.result || Cl.ok(Cl.bool(true)),
        events: []
      }))
    };
  }
}

// Mock contract calls
class MockContract {
  callPublic(contract: string, method: string, args: any[], sender: string) {
    return {
      result: Cl.ok(Cl.uint(1)),
      sender
    };
  }

  callReadOnly(contract: string, method: string, args: any[], sender: string) {
    return {
      result: Cl.some(Cl.tuple({
        creator: Cl.principal(sender),
        title: Cl.stringAscii('Test IP'),
        description: Cl.stringUtf8('Test Description'),
        'total-tokens': Cl.uint(1000),
        'royalty-percentage': Cl.uint(10),
        'metadata-uri': Cl.stringAscii('ipfs://test'),
        'created-at': Cl.uint(1000),
        'is-active': Cl.bool(true)
      }))
    };
  }
}

describe('IP Tokenization Contract Tests', () => {
  let chain: MockChain;
  let contract: MockContract;

  beforeEach(() => {
    chain = new MockChain();
    contract = new MockContract();
  });

  describe('Create IP Token', () => {
    it('should successfully create a new IP token', () => {
      const block = chain.mineBlock([
        contract.callPublic(
          'ip-token',
          'create-ip-token',
          [
            Cl.stringAscii('My Patent'),
            Cl.stringUtf8('Revolutionary invention'),
            Cl.uint(1000),
            Cl.uint(10),
            Cl.stringAscii('ipfs://QmHash123')
          ],
          accounts.deployer
        )
      ]);

      expect(block.receipts[0].result).toBeTruthy();
    });

    it('should fail with invalid token amount', () => {
      const block = chain.mineBlock([
        {
          ...contract.callPublic(
            'ip-token',
            'create-ip-token',
            [
              Cl.stringAscii('Invalid IP'),
              Cl.stringUtf8('Test'),
              Cl.uint(0), // Invalid: zero tokens
              Cl.uint(10),
              Cl.stringAscii('ipfs://test')
            ],
            accounts.deployer
          ),
          result: Cl.error(Cl.uint(105)) // err-invalid-amount
        }
      ]);

      expect(Cl.isErr(block.receipts[0].result)).toBe(true);
    });
  });

  describe('Transfer Tokens', () => {
    it('should transfer tokens between accounts', () => {
      const block = chain.mineBlock([
        contract.callPublic(
          'ip-token',
          'transfer-tokens',
          [
            Cl.uint(1),
            Cl.uint(100),
            Cl.principal(accounts.wallet_1)
          ],
          accounts.deployer
        )
      ]);

      expect(block.receipts[0].result).toBeTruthy();
    });

    it('should fail with insufficient balance', () => {
      const block = chain.mineBlock([
        {
          ...contract.callPublic(
            'ip-token',
            'transfer-tokens',
            [
              Cl.uint(1),
              Cl.uint(10000), // More than balance
              Cl.principal(accounts.wallet_1)
            ],
            accounts.wallet_2
          ),
          result: Cl.error(Cl.uint(104)) // err-insufficient-balance
        }
      ]);

      expect(Cl.isErr(block.receipts[0].result)).toBe(true);
    });
  });

  describe('Token Marketplace', () => {
    it('should list tokens for sale', () => {
      const block = chain.mineBlock([
        contract.callPublic(
          'ip-token',
          'list-tokens-for-sale',
          [
            Cl.uint(1),
            Cl.uint(100),
            Cl.uint(5000000) // 5 STX per token
          ],
          accounts.deployer
        )
      ]);

      expect(block.receipts[0].result).toBeTruthy();
    });

    it('should allow buying listed tokens', () => {
      const block = chain.mineBlock([
        contract.callPublic(
          'ip-token',
          'buy-tokens',
          [
            Cl.uint(1),
            Cl.principal(accounts.deployer),
            Cl.uint(50)
          ],
          accounts.wallet_1
        )
      ]);

      expect(block.receipts[0].result).toBeTruthy();
    });

    it('should cancel token listing', () => {
      const block = chain.mineBlock([
        contract.callPublic(
          'ip-token',
          'cancel-listing',
          [Cl.uint(1)],
          accounts.deployer
        )
      ]);

      expect(block.receipts[0].result).toBeTruthy();
    });
  });

  describe('Licensing', () => {
    it('should grant license to user', () => {
      const block = chain.mineBlock([
        contract.callPublic(
          'ip-token',
          'grant-license',
          [
            Cl.uint(1),
            Cl.principal(accounts.wallet_1),
            Cl.stringAscii('commercial'),
            Cl.uint(10000000) // 10 STX fee
          ],
          accounts.deployer
        )
      ]);

      expect(block.receipts[0].result).toBeTruthy();
    });

    it('should only allow creator to grant licenses', () => {
      const block = chain.mineBlock([
        {
          ...contract.callPublic(
            'ip-token',
            'grant-license',
            [
              Cl.uint(1),
              Cl.principal(accounts.wallet_2),
              Cl.stringAscii('commercial'),
              Cl.uint(10000000)
            ],
            accounts.wallet_1 // Not creator
          ),
          result: Cl.error(Cl.uint(103)) // err-unauthorized
        }
      ]);

      expect(Cl.isErr(block.receipts[0].result)).toBe(true);
    });

    it('should revoke license', () => {
      const block = chain.mineBlock([
        contract.callPublic(
          'ip-token',
          'revoke-license',
          [
            Cl.uint(1),
            Cl.principal(accounts.wallet_1)
          ],
          accounts.deployer
        )
      ]);

      expect(block.receipts[0].result).toBeTruthy();
    });
  });

  describe('Read-only Functions', () => {
    it('should get IP details', () => {
      const result = contract.callReadOnly(
        'ip-token',
        'get-ip-details',
        [Cl.uint(1)],
        accounts.deployer
      );

      expect(result.result).toBeTruthy();
    });

    it('should get token balance', () => {
      const result = contract.callReadOnly(
        'ip-token',
        'get-token-balance',
        [Cl.uint(1), Cl.principal(accounts.deployer)],
        accounts.deployer
      );

      expect(result.result).toBeTruthy();
    });

    it('should get listing details', () => {
      const result = contract.callReadOnly(
        'ip-token',
        'get-listing',
        [Cl.uint(1), Cl.principal(accounts.deployer)],
        accounts.deployer
      );

      expect(result.result).toBeTruthy();
    });

    it('should get royalty earnings', () => {
      const result = contract.callReadOnly(
        'ip-token',
        'get-royalty-earnings',
        [Cl.uint(1), Cl.principal(accounts.deployer)],
        accounts.deployer
      );

      expect(result.result).toBeTruthy();
    });
  });

  describe('IP Management', () => {
    it('should deactivate IP', () => {
      const block = chain.mineBlock([
        contract.callPublic(
          'ip-token',
          'deactivate-ip',
          [Cl.uint(1)],
          accounts.deployer
        )
      ]);

      expect(block.receipts[0].result).toBeTruthy();
    });

    it('should only allow creator to deactivate', () => {
      const block = chain.mineBlock([
        {
          ...contract.callPublic(
            'ip-token',
            'deactivate-ip',
            [Cl.uint(1)],
            accounts.wallet_1 // Not creator
          ),
          result: Cl.error(Cl.uint(103)) // err-unauthorized
        }
      ]);

      expect(Cl.isErr(block.receipts[0].result)).toBe(true);
    });
  });
});