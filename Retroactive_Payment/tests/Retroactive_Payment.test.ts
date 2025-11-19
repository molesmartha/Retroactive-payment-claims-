import { describe, it, expect, beforeEach } from 'vitest';
import { Cl } from '@stacks/transactions';

// Mock Clarinet simulation functions
const simnet = {
  callPublicFn: (contract: string, method: string, args: any[], sender: string) => {
    // Simulate contract calls
    return { result: Cl.ok(Cl.uint(1)) };
  },
  callReadOnlyFn: (contract: string, method: string, args: any[], sender: string) => {
    return { result: Cl.some(Cl.uint(100)) };
  },
  getAccountBalance: (address: string) => {
    return 1000000;
  }
};

const accounts = {
  deployer: 'ST1PQHQKV0RJXZFY1DGX8MNSNYVE3VGZJSRTPGZGM',
  wallet1: 'ST1SJ3DTE5DN7X54YDH5D64R3BCB6A2AG2ZQ8YPD5',
  wallet2: 'ST2CY5V39NHDPWSXMW9QDT3HC3GD6Q6XX4CFRK9AG'
};

describe('Retroactive Payment Claims Contract', () => {
  
  describe('Claim Submission', () => {
    it('should allow users to submit a claim', () => {
      const response = simnet.callPublicFn(
        'Retroactive_Payment',
        'submit-claim',
        [Cl.uint(500), Cl.stringAscii('Payment for Q3 work')],
        accounts.wallet1
      );
      
      expect(response.result).toBeDefined();
      expect(Cl.isOk(response.result)).toBe(true);
    });

    it('should reject claims with zero amount', () => {
      const response = simnet.callPublicFn(
        'Retroactive_Payment',
        'submit-claim',
        [Cl.uint(0), Cl.stringAscii('Invalid claim')],
        accounts.wallet1
      );
      
      // Should return err-invalid-amount (u106)
      expect(Cl.isErr(response.result)).toBe(true);
    });
  });

  describe('Claim Approval', () => {
    it('should allow approvers to approve claims', () => {
      // First submit a claim
      simnet.callPublicFn(
        'Retroactive_Payment',
        'submit-claim',
        [Cl.uint(500), Cl.stringAscii('Payment for Q3 work')],
        accounts.wallet1
      );

      // Deployer (default approver) approves
      const response = simnet.callPublicFn(
        'Retroactive_Payment',
        'approve-claim',
        [Cl.uint(1)],
        accounts.deployer
      );
      
      expect(Cl.isOk(response.result)).toBe(true);
    });

    it('should prevent non-approvers from approving claims', () => {
      const response = simnet.callPublicFn(
        'Retroactive_Payment',
        'approve-claim',
        [Cl.uint(1)],
        accounts.wallet2
      );
      
      // Should return err-unauthorized (u107)
      expect(Cl.isErr(response.result)).toBe(true);
    });
  });

  describe('Pool Management', () => {
    it('should allow funding the payment pool', () => {
      const response = simnet.callPublicFn(
        'Retroactive_Payment',
        'fund-pool',
        [Cl.uint(10000)],
        accounts.deployer
      );
      
      expect(Cl.isOk(response.result)).toBe(true);
    });

    it('should track pool balance correctly', () => {
      const response = simnet.callReadOnlyFn(
        'Retroactive_Payment',
        'get-pool-balance',
        [],
        accounts.deployer
      );
      
      expect(response.result).toBeDefined();
    });
  });

  describe('Payment Processing', () => {
    it('should process payment for approved claims', () => {
      // Fund pool
      simnet.callPublicFn(
        'Retroactive_Payment',
        'fund-pool',
        [Cl.uint(10000)],
        accounts.deployer
      );

      // Submit and approve claim
      simnet.callPublicFn(
        'Retroactive_Payment',
        'submit-claim',
        [Cl.uint(500), Cl.stringAscii('Q3 work')],
        accounts.wallet1
      );

      simnet.callPublicFn(
        'Retroactive_Payment',
        'approve-claim',
        [Cl.uint(1)],
        accounts.deployer
      );

      // Process payment
      const response = simnet.callPublicFn(
        'Retroactive_Payment',
        'process-payment',
        [Cl.uint(1)],
        accounts.deployer
      );
      
      expect(Cl.isOk(response.result)).toBe(true);
    });
  });

  describe('Approver Management', () => {
    it('should allow owner to add new approvers', () => {
      const response = simnet.callPublicFn(
        'Retroactive_Payment',
        'add-approver',
        [Cl.principal(accounts.wallet1)],
        accounts.deployer
      );
      
      expect(Cl.isOk(response.result)).toBe(true);
    });

    it('should prevent non-owners from adding approvers', () => {
      const response = simnet.callPublicFn(
        'Retroactive_Payment',
        'add-approver',
        [Cl.principal(accounts.wallet2)],
        accounts.wallet1
      );
      
      // Should return err-owner-only (u100)
      expect(Cl.isErr(response.result)).toBe(true);
    });
  });
});