// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import "../lib/forge-std/src/Test.sol";
import "../src/RealEstateFund.sol";
import "../lib/openzeppelin-contracts/contracts/token/ERC20/ERC20.sol";

contract MockToken is ERC20 {
    constructor() ERC20("MockToken", "MKT") {}

    function mint(address to, uint256 amount) external {
        _mint(to, amount);
    }
}

contract ReentrantAttacker {
    RealEstateFund fund;
    uint256 propertyId;

    constructor(address fundAddr, uint256 id) {
        fund = RealEstateFund(fundAddr);
        propertyId = id;
    }

    fallback() external payable {
        fund.withdraw(propertyId);
        // Intento de reentrancia
    }

    function attack() external {
        fund.withdraw(propertyId);
    }
}


contract RealEstateFundTest is Test {

    // ----------------------------------------
    // VARIABLES
    // ----------------------------------------
    RealEstateFund fund;
    MockToken token;

    address owner = address(1);
    address user1 = address(2);
    address user2 = address(3);

    // ----------------------------------------
    // SETUP
    // ----------------------------------------
    function setUp() public {
        token = new MockToken();

        fund = new RealEstateFund(
            address(token),
            owner
        );

        token.mint(user1, 1_000_000 ether);
        token.mint(user2, 1_000_000 ether);

        token.mint(owner, 1_000_000 ether);


        vm.label(owner, "OWNER");
        vm.label(user1, "USER1");
        vm.label(user2, "USER2");
        vm.label(address(fund), "FUND");
        vm.label(address(token), "TOKEN");
    }

    function readProperty(uint256 propertyId)
        internal
        view
        returns (
            uint256 id,
            uint256 price,
            uint256 createdAt,
            uint256 totalInvested,
            bool isActive,
            bool isSold,
            uint256 soldAt,
            bool exists
        )
    {
        return fund.properties(propertyId);
    }

    // ------------------------------------------------------
    // 2. TESTS DEL CONSTRUCTOR
    // ------------------------------------------------------

    function testConstructorStoresTokenCorrectly() public {
        assertEq(address(fund.investmentToken()), address(token));
    }

    function testConstructorStoresOwnerCorrectly() public {
        assertEq(fund.owner(), owner);
    }

    function testConstructorRevertsIfTokenIsZero() public {
        vm.expectRevert(bytes("E-01"));
        new RealEstateFund(address(0), owner);
    }

    // ------------------------------------------------------
    // 4. MIN / MAX CONTRIBUTION
    // ------------------------------------------------------

    function testGetMinContribution() public {
        vm.startPrank(owner);
        uint256 price = 100_000 ether;
        uint256 propertyId = fund.createProperty(price);
        vm.stopPrank();

        uint256 expectedMin = (price * fund.MIN_CONTRIBUTION_PERCENT()) / 100;
        uint256 minContribution = fund.getMinContribution(propertyId);

        assertEq(minContribution, expectedMin);
    }

    function testGetMaxContribution() public {
        vm.startPrank(owner);
        uint256 price = 100_000 ether;
        uint256 propertyId = fund.createProperty(price);
        vm.stopPrank();

        uint256 expectedMax = (price * fund.MAX_CONTRIBUTION_PERCENT()) / 100;
        uint256 maxContribution = fund.getMaxContribution(propertyId);

        assertEq(maxContribution, expectedMax);
    }

    function testGetMinContributionRevertsIfPropertyNotExist() public {
        vm.expectRevert(bytes("E-02"));
        fund.getMinContribution(777);
    }

    function testGetMaxContributionRevertsIfPropertyNotExist() public {
        vm.expectRevert(bytes("E-02"));
        fund.getMaxContribution(888);
    }

    // ------------------------------------------------------
    // 5. INVEST()
    // ------------------------------------------------------

    function createDefaultProperty() internal returns (uint256) {
        vm.prank(owner);
        return fund.createProperty(100_000 ether);
    }

    function investForUser(address user, uint256 propertyId, uint256 amount) internal {
        vm.startPrank(user);
        token.approve(address(fund), amount);
        fund.invest(propertyId, amount);
        vm.stopPrank();
    }

    function fundContract(uint256 amount) internal {
        vm.startPrank(owner);
        token.approve(address(fund), amount);
        fund.fundRewards(amount);
        vm.stopPrank();
    }

    function testSetPropertyActiveToggle() public {
        uint256 propertyId = createDefaultProperty();

        // Apagar
        vm.prank(owner);
        fund.setPropertyActive(propertyId, false);

        (, , , , bool a1,,,) = readProperty(propertyId);
        assertEq(a1, false);

        // Encender
        vm.prank(owner);
        fund.setPropertyActive(propertyId, true);

        (, , , , bool a2,,,) = readProperty(propertyId);
        assertEq(a2, true);
    }

    function testSellPropertyTogglesFlag() public {
        uint256 propertyId = createDefaultProperty();

        // Antes
        (, , , , , bool soldBefore,,) = readProperty(propertyId);
        assertFalse(soldBefore);

        // Vender
        vm.prank(owner);
        fund.sellProperty(propertyId);

        // Después
        (, , , , , bool soldAfter,,) = readProperty(propertyId);
        assertTrue(soldAfter);
    }

    function testPreviewExactlyAtMinLockPeriod() public {
        uint256 propertyId = createDefaultProperty();

        investForUser(user1, propertyId, 20_000 ether);

        // exacto al límite
        vm.warp(block.timestamp + fund.MIN_LOCK_PERIOD());

        (uint256 principal, uint256 reward, uint256 penalty) =
            fund.previewWithdraw(propertyId, user1);

        assertEq(principal, 20_000 ether);
        assertEq(reward, 0);
        assertEq(penalty, 0);
    }

    function testPreviewExactlyAtMaxRewardPeriod() public {
        uint256 propertyId = createDefaultProperty();

        investForUser(user1, propertyId, 20_000 ether);

        vm.warp(block.timestamp + fund.MAX_REWARD_PERIOD());

        (uint256 principal, uint256 reward, uint256 penalty) =
            fund.previewWithdraw(propertyId, user1);

        uint256 expectedReward =
            (20_000 ether * fund.REWARD_PERCENT()) / 100;

        assertEq(principal, 20_000 ether);
        assertEq(reward, expectedReward);
        assertEq(penalty, 0);
    }

// ------------------------------------------------------
// 6. TESTS DE previewWithdraw()
// ------------------------------------------------------

    function testPreviewRevertsIfNoInvestment() public {
        uint256 propertyId = createDefaultProperty();

        vm.expectRevert(bytes("E-13"));
        fund.previewWithdraw(propertyId, user1);
    }

    function testPreviewRevertsIfAlreadyWithdrawn() public {
        uint256 propertyId = createDefaultProperty();

        // invest
        investForUser(user1, propertyId, 20_000 ether);

        // Simulamos un withdraw para marcar withdrawn = true
        vm.prank(user1);
        fund.withdraw(propertyId);

        // Ahora preview debe revertir
        vm.expectRevert(bytes("E-14"));
        fund.previewWithdraw(propertyId, user1);
    }

    function testPreviewEarlyWithdrawPenalty() public {
        uint256 propertyId = createDefaultProperty();

        investForUser(user1, propertyId, 20_000 ether);

        // warp menos de 1 año
        vm.warp(block.timestamp + 300 days);

        (uint256 principal, uint256 reward, uint256 penalty) = fund.previewWithdraw(propertyId, user1);

        assertEq(principal, 20_000 ether - (20_000 ether * fund.PENALTY_PERCENT() / 100));
        assertEq(reward, 0);
        assertEq(penalty, (20_000 ether * fund.PENALTY_PERCENT()) / 100);
    }

    function testWithdrawRewardOnlyByTimeNotSale() public {
        uint256 propertyId = createDefaultProperty();

        investForUser(user1, propertyId, 20_000 ether);

        vm.warp(block.timestamp + fund.MAX_REWARD_PERIOD() + 1);

        fundContract(50_000 ether);

        uint256 before = token.balanceOf(user1);

        uint256 expectedReward = (20_000 ether * fund.REWARD_PERCENT()) / 100;

        vm.prank(user1);
        fund.withdraw(propertyId);

        uint256 afterBal = token.balanceOf(user1);

        assertEq(afterBal, before + 20_000 ether + expectedReward);
    }


    function testPreviewWithdrawNoRewardBetween1and3Years() public {
        uint256 propertyId = createDefaultProperty();

        investForUser(user1, propertyId, 20_000 ether);

        // 1.5 años
        vm.warp(block.timestamp + 550 days);

        (uint256 principal, uint256 reward, uint256 penalty) = fund.previewWithdraw(propertyId, user1);

        assertEq(principal, 20_000 ether);
        assertEq(reward, 0);
        assertEq(penalty, 0);
    }

    function testPreviewRewardOnlyByTimeNotBySale() public {
        uint256 propertyId = createDefaultProperty();

        investForUser(user1, propertyId, 20_000 ether);

        // Pasan más de 3 años, pero NO vendemos la propiedad
        vm.warp(block.timestamp + fund.MAX_REWARD_PERIOD() + 5);

        (uint256 principal, uint256 reward, uint256 penalty) =
            fund.previewWithdraw(propertyId, user1);

        uint256 expectedReward = (20_000 ether * fund.REWARD_PERCENT()) / 100;

        assertEq(principal, 20_000 ether);
        assertEq(reward, expectedReward);
        assertEq(penalty, 0);
    }

    function testPreviewRewardAfter3Years() public {
        uint256 propertyId = createDefaultProperty();

        investForUser(user1, propertyId, 20_000 ether);

        // > 3 años
        vm.warp(block.timestamp + fund.MAX_REWARD_PERIOD() + 1);

        (uint256 principal, uint256 reward, uint256 penalty) = fund.previewWithdraw(propertyId, user1);

        uint256 expectedReward = (20_000 ether * fund.REWARD_PERCENT()) / 100;

        assertEq(principal, 20_000 ether);
        assertEq(reward, expectedReward);
        assertEq(penalty, 0);
    }

    function testPreviewRewardIfPropertySold() public {
        uint256 propertyId = createDefaultProperty();

        investForUser(user1, propertyId, 20_000 ether);

        // owner vende propiedad ANTES de 1 año
        vm.prank(owner);
        fund.sellProperty(propertyId);

        (uint256 principal, uint256 reward, uint256 penalty) = fund.previewWithdraw(propertyId, user1);

        uint256 expectedReward = (20_000 ether * fund.REWARD_PERCENT()) / 100;

        assertEq(principal, 20_000 ether);
        assertEq(reward, expectedReward);
        assertEq(penalty, 0);
    }

    function testWithdrawEarlyPenalty() public {
        uint256 propertyId = createDefaultProperty();
        investForUser(user1, propertyId, 20_000 ether);

        // Esperar menos de 1 año
        vm.warp(block.timestamp + 200 days);

        // Fondear contrato con tokens suficientes
        fundContract(100_000 ether);

        uint256 userBalanceBefore = token.balanceOf(user1);

        vm.prank(user1);
        fund.withdraw(propertyId);

        uint256 expectedPenalty = (20_000 ether * fund.PENALTY_PERCENT()) / 100;
        uint256 expectedPrincipal = 20_000 ether - expectedPenalty;

        uint256 userBalanceAfter = token.balanceOf(user1);

        assertEq(userBalanceAfter, userBalanceBefore + expectedPrincipal);
    }

    function testWithdrawBetween1and3YearsNoReward() public {
        uint256 propertyId = createDefaultProperty();
        investForUser(user1, propertyId, 20_000 ether);

        vm.warp(block.timestamp + 500 days);

        fundContract(100_000 ether);

        uint256 before = token.balanceOf(user1);

        vm.prank(user1);
        fund.withdraw(propertyId);

        uint256 afterBal = token.balanceOf(user1);

        assertEq(afterBal, before + 20_000 ether);
    }

    function testWithdrawIfPropertySoldGetsReward() public {
        uint256 propertyId = createDefaultProperty();
        investForUser(user1, propertyId, 20_000 ether);

        // owner vende la propiedad
        vm.prank(owner);
        fund.sellProperty(propertyId);

        fundContract(100_000 ether);

        uint256 before = token.balanceOf(user1);

        uint256 reward = (20_000 ether * fund.REWARD_PERCENT()) / 100;

        vm.prank(user1);
        fund.withdraw(propertyId);

        uint256 afterBal = token.balanceOf(user1);

        assertEq(afterBal, before + 20_000 ether + reward);
    }

    function testWithdrawRevertsIfAlreadyWithdrawn() public {
        uint256 propertyId = createDefaultProperty();
        investForUser(user1, propertyId, 20_000 ether);

        fundContract(100_000 ether);

        vm.prank(user1);
        fund.withdraw(propertyId);

        vm.expectRevert(bytes("E-14"));
        vm.prank(user1);
        fund.withdraw(propertyId);
    }
    
    function testWithdrawRevertsIfNoInvestment() public {
        uint256 propertyId = createDefaultProperty();

        vm.expectRevert(bytes("E-13"));
        vm.prank(user1);
        fund.withdraw(propertyId);
    }

    function testWithdrawRevertsIfContractHasInsufficientBalance() public {
        uint256 propertyId = createDefaultProperty();
        investForUser(user1, propertyId, 20_000 ether);

        // Pasan más de 3 años → requiere reward
        vm.warp(block.timestamp + fund.MAX_REWARD_PERIOD() + 1);

        // NO fondeamos → el contrato no tiene tokens

        vm.expectRevert(bytes("E-15"));
        vm.prank(user1);
        fund.withdraw(propertyId);
    }

    function testWithdrawSetsTotalInvestedToZero() public {
        uint256 propertyId = createDefaultProperty();

        investForUser(user1, propertyId, 20_000 ether);

        // Fondear contrato
        fundContract(100_000 ether);

        // Confirmamos estado antes
        (, , , uint256 investedBefore, , , , ) = readProperty(propertyId);
        assertEq(investedBefore, 20_000 ether);

        // Retirar
        vm.prank(user1);
        fund.withdraw(propertyId);

        // Confirmamos totalInvested == 0
        (, , , uint256 investedAfter, , , , ) = readProperty(propertyId);
        assertEq(investedAfter, 0);
    }




    function testWithdrawIsNonReentrant() public {
        uint256 propertyId = createDefaultProperty();
        investForUser(user1, propertyId, 20_000 ether);

        fundContract(100_000 ether);

        // Deploy attacker
        ReentrantAttacker attacker = new ReentrantAttacker(address(fund), propertyId);

        vm.prank(address(attacker));

        vm.expectRevert(); // nonReentrant dispara revert
        attacker.attack();
    }

    function testOwnerCanFundRewards() public {
        uint256 amount = 50_000 ether;

        // Owner tiene tokens (ya los minteamos en setUp)
        uint256 ownerBefore = token.balanceOf(owner);
        uint256 fundBefore = token.balanceOf(address(fund));

        vm.startPrank(owner);
        token.approve(address(fund), amount);
        fund.fundRewards(amount);
        vm.stopPrank();

        uint256 ownerAfter = token.balanceOf(owner);
        uint256 fundAfter = token.balanceOf(address(fund));

        // Validaciones
        assertEq(ownerAfter, ownerBefore - amount);
        assertEq(fundAfter, fundBefore + amount);
    }

    function testFundRewardsRevertsIfAmountZero() public {
        vm.startPrank(owner);
        token.approve(address(fund), 0);

        vm.expectRevert(bytes("E-16"));
        fund.fundRewards(0);

        vm.stopPrank();
    }

    function testNonOwnerCannotFundRewards() public {
        vm.startPrank(user1);
        token.approve(address(fund), 1_000 ether);

        vm.expectRevert(); // OnlyOwner revert
        fund.fundRewards(1_000 ether);

        vm.stopPrank();
    }

    function testFundRewardsIncreasesContractBalance() public {
        uint256 amount = 75_000 ether;

        uint256 beforeBal = token.balanceOf(address(fund));

        vm.startPrank(owner);
        token.approve(address(fund), amount);
        fund.fundRewards(amount);
        vm.stopPrank();

        uint256 afterBal = token.balanceOf(address(fund));

        assertEq(afterBal, beforeBal + amount);
    }

}
