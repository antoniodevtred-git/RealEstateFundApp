// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import "../lib/openzeppelin-contracts/contracts/access/Ownable.sol";
import "../lib/openzeppelin-contracts/contracts/utils/ReentrancyGuard.sol";
import "../lib/openzeppelin-contracts/contracts/token/ERC20/IERC20.sol";
import "../lib/openzeppelin-contracts/contracts/token/ERC20/utils/SafeERC20.sol";

contract RealEstateFund is Ownable, ReentrancyGuard {
    using SafeERC20 for IERC20;

    IERC20 public immutable investmentToken;

    uint256 public constant MIN_LOCK_PERIOD = 365 days;          // 1 año
    uint256 public constant MAX_REWARD_PERIOD = 365 days * 3;    // 3 años
    uint256 public constant MIN_CONTRIBUTION_PERCENT = 15;       // 15%
    uint256 public constant MAX_CONTRIBUTION_PERCENT = 50;       // 50%
    uint256 public constant REWARD_PERCENT = 20;                 // 20% de la inversión
    uint256 public constant PENALTY_PERCENT = 10;                // 10% penalización early

    struct Property {
        uint256 id;
        uint256 price;          // en unidades del token ERC20
        uint256 createdAt;
        uint256 totalInvested;  // suma de todas las inversiones activas
        bool isActive;
        bool isSold;
        uint256 soldAt;
        bool exists;
    }

    struct Investment {
        uint256 amount;         // cantidad invertida
        uint256 investedAt;     // timestamp de inversión
        bool withdrawn;         // si ya se retiró
    }

    // propertyId => Property
    mapping(uint256 => Property) public properties;

    // propertyId => investor => Investment
    mapping(uint256 => mapping(address => Investment)) public investments;

    uint256 public nextPropertyId;

    // ===== Eventos =====
    event PropertyCreated(uint256 indexed propertyId, uint256 price);
    event PropertyUpdated(uint256 indexed propertyId, uint256 newPrice);
    event PropertyStatusChanged(uint256 indexed propertyId, bool isActive);
    event PropertySold(uint256 indexed propertyId, uint256 soldAt);
    event Invested(uint256 indexed propertyId, address indexed investor, uint256 amount);
    event Withdrawn(
        uint256 indexed propertyId,
        address indexed investor,
        uint256 principal,
        uint256 reward,
        uint256 penalty
    );

    constructor(address investmentToken_, address owner_) Ownable(owner_) {
        require(investmentToken_ != address(0), "E-01"); // Invalid token
        investmentToken = IERC20(investmentToken_);
    }

    // ===== Modificadores internos =====

    modifier onlyExistingProperty(uint256 propertyId_) {
        require(properties[propertyId_].exists, "E-02"); // Property does not exist
        _;
    }

    // ===== Funciones de administración (CRUD de propiedades) =====

    function createProperty(uint256 price_) external onlyOwner returns (uint256) {
        require(price_ > 0, "E-03"); // Price must be > 0

        uint256 propertyId = nextPropertyId;
        nextPropertyId++;

        properties[propertyId] = Property({
            id: propertyId,
            price: price_,
            createdAt: block.timestamp,
            totalInvested: 0,
            isActive: true,
            isSold: false,
            soldAt: 0,
            exists: true
        });

        emit PropertyCreated(propertyId, price_);
        return propertyId;
    }

    /// @notice Permite actualizar el precio de la propiedad solo si aún no tiene inversión
    function updatePropertyPrice(uint256 propertyId_, uint256 newPrice_)
        external
        onlyOwner
        onlyExistingProperty(propertyId_)
    {
        Property storage prop = properties[propertyId_];
        require(prop.totalInvested == 0, "E-04"); // Property already funded
        require(newPrice_ > 0, "E-03");           // Price must be > 0

        prop.price = newPrice_;

        emit PropertyUpdated(propertyId_, newPrice_);
    }

    /// @notice Activa o desactiva una propiedad
    function setPropertyActive(uint256 propertyId_, bool isActive_)
        external
        onlyOwner
        onlyExistingProperty(propertyId_)
    {
        Property storage prop = properties[propertyId_];
        prop.isActive = isActive_;
        emit PropertyStatusChanged(propertyId_, isActive_);
    }

    /// @notice Marca una propiedad como vendida
    function sellProperty(uint256 propertyId_)
        external
        onlyOwner
        onlyExistingProperty(propertyId_)
    {
        Property storage prop = properties[propertyId_];
        require(!prop.isSold, "E-05"); // Already sold

        prop.isSold = true;
        prop.soldAt = block.timestamp;

        emit PropertySold(propertyId_, prop.soldAt);
    }

    // ===== Vista: contribución mínima y máxima =====

    function getMinContribution(uint256 propertyId_) public view onlyExistingProperty(propertyId_) returns (uint256) {
        Property storage prop = properties[propertyId_];
        return (prop.price * MIN_CONTRIBUTION_PERCENT) / 100;
    }

    function getMaxContribution(uint256 propertyId_) public view onlyExistingProperty(propertyId_) returns (uint256) {
        Property storage prop = properties[propertyId_];
        return (prop.price * MAX_CONTRIBUTION_PERCENT) / 100;
    }

    // ===== Inversión (CEI aplicado) =====

    function invest(uint256 propertyId_, uint256 amount_)
        external
        nonReentrant
        onlyExistingProperty(propertyId_)
    {
        // CHECKS
        require(amount_ > 0, "E-16"); // Amount must be > 0

        Property storage prop = properties[propertyId_];
        require(prop.isActive, "E-07"); // Property not active
        require(!prop.isSold, "E-08");  // Property already sold

        Investment storage inv = investments[propertyId_][msg.sender];
        require(inv.amount == 0, "E-09"); // Already invested in this property

        uint256 minContribution = getMinContribution(propertyId_);
        uint256 maxContribution = getMaxContribution(propertyId_);

        require(amount_ >= minContribution, "E-10"); // Below min contribution
        require(amount_ <= maxContribution, "E-11"); // Above max contribution
        require(prop.totalInvested + amount_ <= prop.price, "E-12"); // Property fully funded

        // EFFECTS
        prop.totalInvested += amount_;
        inv.amount = amount_;
        inv.investedAt = block.timestamp;
        inv.withdrawn = false;

        // INTERACTIONS
        investmentToken.safeTransferFrom(msg.sender, address(this), amount_);

        emit Invested(propertyId_, msg.sender, amount_);
    }

    // ===== Cálculo de payout según reglas =====

    function previewWithdraw(uint256 propertyId_, address investor_)
        public
        view
        onlyExistingProperty(propertyId_)
        returns (uint256 principal, uint256 reward, uint256 penalty)
    {
        Investment memory inv = investments[propertyId_][investor_];
        require(inv.amount > 0, "E-13");    // No investment
        require(!inv.withdrawn, "E-14");    // Already withdrawn

        Property memory prop = properties[propertyId_];

        uint256 amount = inv.amount;
        uint256 investedAt = inv.investedAt;
        uint256 timeElapsed = block.timestamp - investedAt;

        bool qualifiesForFullReward = prop.isSold || (timeElapsed >= MAX_REWARD_PERIOD);

        if (qualifiesForFullReward) {
            principal = amount;
            reward = (amount * REWARD_PERCENT) / 100;
            penalty = 0;
        } else {
            if (timeElapsed < MIN_LOCK_PERIOD) {
                // Early withdraw antes de 1 año: penalización 10%, sin reward
                uint256 penaltyAmount = (amount * PENALTY_PERCENT) / 100;
                principal = amount - penaltyAmount;
                reward = 0;
                penalty = penaltyAmount;
            } else {
                // Entre 1 y 3 años y la propiedad NO se ha vendido: sin reward, sin penalización
                principal = amount;
                reward = 0;
                penalty = 0;
            }
        }
    }

    function withdraw(uint256 propertyId_) external nonReentrant onlyExistingProperty(propertyId_) {
        Investment storage inv = investments[propertyId_][msg.sender];
        require(inv.amount > 0, "E-13"); // No investment
        require(!inv.withdrawn, "E-14"); // Already withdrawn

        Property storage prop = properties[propertyId_];

        // Solo lectura (no toca estado)
        (uint256 principal, uint256 reward, uint256 penalty) = previewWithdraw(propertyId_, msg.sender);
        uint256 totalPayout = principal + reward;

        require(
            investmentToken.balanceOf(address(this)) >= totalPayout,
            "E-15" // Insufficient contract balance
        );

        // EFFECTS
        inv.withdrawn = true;
        prop.totalInvested -= inv.amount;

        // INTERACTIONS
        investmentToken.safeTransfer(msg.sender, totalPayout);

        emit Withdrawn(propertyId_, msg.sender, principal, reward, penalty);
    }

    // ===== Función para que el owner fondee el contrato con tokens para rewards =====

    function fundRewards(uint256 amount_) external onlyOwner {
        require(amount_ > 0, "E-16"); // Amount must be > 0
        investmentToken.safeTransferFrom(msg.sender, address(this), amount_);
    }

    
}
