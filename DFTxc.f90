!===============================================================================
! DFTxc.f90: Native Pure-Fortran 2008 DFT Exchange-Correlation Functional Library
!            for Multiwfn (zero external dependencies, OpenMP thread-safe).
!
! Conventions:
!   * Atomic units throughout.
!   * Closed-shell (RKS) inputs:
!       rho   = total electron density rho_alpha + rho_beta
!       sigma = |grad(rho)|^2
!       tau   = total positive-definite kinetic energy density
!             = (1/2) sum_i n_i |grad(psi_i)|^2  (same as Multiwfn Lagkin)
!   * Open-shell (UKS) inputs:
!       rhoa, rhob                = spin densities
!       sigmaaa, sigmaab, sigmabb = |grad(rhoa)|^2, grad(rhoa).grad(rhob), |grad(rhob)|^2
!       taua, taub                = spin kinetic energy densities (with 1/2 factor)
!   * Outputs:
!       zk = exchange-correlation energy density per unit volume f_xc,
!            such that E_xc = int zk(r) dr.
!       All 1st derivatives (vrho, vsigma, vtau, ...) and 2nd derivatives
!       (v2rho2, v2rhosigma, ...) are exact partial derivatives of zk = f_xc
!       with respect to the stated inputs (no Daresbury scaling factors).
!
! Derivative orders & internal architecture:
!   ideriv = 0: zk only (L1-blocked flat vectorized scalar path)
!   ideriv = 1: zk + exact 1st partial derivatives (L1-blocked flat vectorized
!               analytical chain-rule / reverse-mode path; Libxc-class speed)
!   ideriv = 2: zk + exact 1st and 2nd partial derivatives (compact 2nd-order
!               forward-mode AD path using j3/j7 jets; zero code bloat)
!
! Supported functionals (pure semilocal DFT parts; separate X, C, and XC):
!   Legacy LDA/GGA (replacing DFTxclib.F):
!     Exchange    : LDA (Slater/Dirac), B88, PBE, PW91
!     Correlation : VWN5, P86 (PZ81 LDA base), LYP, PW91, PBE
!     Combined XC : B97 (Becke 1997 semilocal part), HCTH/407,
!                   SVWN5, BP86, BLYP, BPW91, PBE, PW91
!   New pure meta-GGAs:
!     TPSS (X, C, XC), revTPSS (X, C, XC; incl. 2011 erratum),
!     r2SCAN (X, C, XC; incl. 2020 erratum), MN15-L (X, C, XC),
!     B97M-rV / B97M-V (semilocal X, C, XC; excluding nonlocal rVV10/VV10)
!   Pure semilocal DFT parts of popular hybrids (excluding HF and D2/VV10):
!     wB97X-D (SR-GGA X omega=0.2, C, XC),
!     wB97M-V (SR-mGGA X omega=0.3, C, XC),
!     M06-2X  (54% HF hybrid DFT part: X, C, XC),
!     MN15    (44% HF hybrid DFT part: X, C, XC)
!===============================================================================
module DFTxc
  implicit none
  private

  ! Working precision (IEEE 754 double precision, identical to real*8)
  integer, parameter :: wp = selected_real_kind(15, 307)

  ! Functional family / kind tags
  integer, parameter, public :: XC_FAMILY_LDA  = 1
  integer, parameter, public :: XC_FAMILY_GGA  = 2
  integer, parameter, public :: XC_FAMILY_MGGA = 3

  integer, parameter, public :: XC_KIND_X  = 1
  integer, parameter, public :: XC_KIND_C  = 2
  integer, parameter, public :: XC_KIND_XC = 3

  !-------------------- Public Functional Identifiers --------------------
  ! Exchange functionals (1..99)
  integer, parameter, public :: XC_X_LDA     = 1
  integer, parameter, public :: XC_X_B88     = 2
  integer, parameter, public :: XC_X_PBE     = 3
  integer, parameter, public :: XC_X_PW91    = 4
  integer, parameter, public :: XC_X_TPSS    = 5
  integer, parameter, public :: XC_X_REVTPSS = 6
  integer, parameter, public :: XC_X_R2SCAN  = 7
  integer, parameter, public :: XC_X_MN15L   = 8
  integer, parameter, public :: XC_X_B97     = 9
  integer, parameter, public :: XC_X_HCTH407 = 10
  integer, parameter, public :: XC_X_B97MRV  = 11
  integer, parameter, public :: XC_X_WB97XD  = 12
  integer, parameter, public :: XC_X_WB97MV  = 13
  integer, parameter, public :: XC_X_M062X   = 14
  integer, parameter, public :: XC_X_MN15    = 15

  ! Correlation functionals (101..199)
  integer, parameter, public :: XC_C_VWN5    = 101
  integer, parameter, public :: XC_C_P86     = 102
  integer, parameter, public :: XC_C_LYP     = 103
  integer, parameter, public :: XC_C_PW91    = 104
  integer, parameter, public :: XC_C_PBE     = 105
  integer, parameter, public :: XC_C_TPSS    = 106
  integer, parameter, public :: XC_C_REVTPSS = 107
  integer, parameter, public :: XC_C_R2SCAN  = 108
  integer, parameter, public :: XC_C_MN15L   = 109
  integer, parameter, public :: XC_C_B97     = 110
  integer, parameter, public :: XC_C_HCTH407 = 111
  integer, parameter, public :: XC_C_B97MRV  = 112
  integer, parameter, public :: XC_C_WB97XD  = 113
  integer, parameter, public :: XC_C_WB97MV  = 114
  integer, parameter, public :: XC_C_M062X   = 115
  integer, parameter, public :: XC_C_MN15    = 116

  ! Combined XC functionals (201..299)
  integer, parameter, public :: XC_XC_SVWN5   = 201
  integer, parameter, public :: XC_XC_BP86    = 202
  integer, parameter, public :: XC_XC_BLYP    = 203
  integer, parameter, public :: XC_XC_BPW91   = 204
  integer, parameter, public :: XC_XC_PBE     = 205
  integer, parameter, public :: XC_XC_PW91    = 206
  integer, parameter, public :: XC_XC_B97     = 207
  integer, parameter, public :: XC_XC_HCTH407 = 208
  integer, parameter, public :: XC_XC_TPSS    = 209
  integer, parameter, public :: XC_XC_REVTPSS = 210
  integer, parameter, public :: XC_XC_R2SCAN  = 211
  integer, parameter, public :: XC_XC_MN15L   = 212
  integer, parameter, public :: XC_XC_B97MRV  = 213
  integer, parameter, public :: XC_XC_WB97XD  = 214
  integer, parameter, public :: XC_XC_WB97MV  = 215
  integer, parameter, public :: XC_XC_M062X   = 216
  integer, parameter, public :: XC_XC_MN15    = 217

  ! Public procedures
  public :: DFTxc_info, DFTxc_sel_to_id, DFTxc_is_mgga
  public :: DFTxc_eval_rks, DFTxc_eval_uks
  public :: DFTxc_point_rks, DFTxc_point_uks

  !-------------------- Fundamental Mathematical Constants --------------------
  real(wp), parameter :: PI         = 3.14159265358979323846264338327950288_wp
  real(wp), parameter :: SQRT_PI    = 1.77245385090551602729816748334114518_wp
  real(wp), parameter :: CBRT2      = 1.25992104989487316476721060727822835_wp ! 2^(1/3)
  real(wp), parameter :: CBRT2_2    = 1.58740105196819947475170563927230826_wp ! 2^(2/3)
  real(wp), parameter :: CBRT2_4    = 2.51984209978974632953442121455645670_wp ! 2^(4/3)
  real(wp), parameter :: CBRT2_5    = 3.17480210393639894950341127854461652_wp ! 2^(5/3)
  real(wp), parameter :: RS_FACTOR  = 0.62035049089940001666800681204777817_wp ! (3/(4*pi))^(1/3)
  real(wp), parameter :: X_FACTOR_C = 0.93052573634910002500201021807166725_wp ! (3/4)*(6/pi)^(1/3)
  real(wp), parameter :: K_FACTOR_C = 4.55779987234559713728816375959930536_wp ! (3/10)*(6*pi^2)^(2/3)
  real(wp), parameter :: X2S        = 0.12827824385304219430031092544558837_wp ! 1/(2*(6*pi^2)^(1/3))
  real(wp), parameter :: X2S2       = X2S * X2S
  real(wp), parameter :: XT2S       = 0.16162045967399548134176152931521035_wp ! 1/(2*(3*pi^2)^(1/3))
  real(wp), parameter :: XT2S2      = XT2S * XT2S
  real(wp), parameter :: GAMMA_PBE  = 0.03109069086965489503494086371273000_wp ! (1 - ln 2)/pi^2
  real(wp), parameter :: BETA_PBE   = 0.06672455060314922_wp
  real(wp), parameter :: MU_PBE     = 0.2195149727645171_wp
  real(wp), parameter :: KAPPA_PBE  = 0.8040_wp
  real(wp), parameter :: MU_GE      = 10.0_wp / 81.0_wp
  real(wp), parameter :: DENS_TOL   = 1.0e-20_wp
  real(wp), parameter :: MGGA_TOL   = 1.0e-15_wp
  real(wp), parameter :: TAU_FLOOR  = 1.0e-30_wp

  !-------------------- Published Functional Parameter Tables --------------------
  ! PW92 LDA correlation (Perdew & Wang, PRB 45, 13244 (1992))
  ! Standard (imod=0) and high-precision modified (imod=1)
  real(wp), parameter :: PW92_A0(3)  = [ 0.031091_wp,   0.015545_wp,   0.016887_wp  ]
  real(wp), parameter :: PW92_A1(3)  = [ 0.0310907_wp,  0.01554535_wp, 0.0168869_wp ]
  real(wp), parameter :: PW92_AL(3)  = [ 0.21370_wp,    0.20548_wp,    0.11125_wp   ]
  real(wp), parameter :: PW92_B1(3)  = [ 7.5957_wp,    14.1189_wp,    10.357_wp     ]
  real(wp), parameter :: PW92_B2(3)  = [ 3.5876_wp,     6.1977_wp,     3.6231_wp    ]
  real(wp), parameter :: PW92_B3(3)  = [ 1.6382_wp,     3.3662_wp,     0.88026_wp   ]
  real(wp), parameter :: PW92_B4(3)  = [ 0.49294_wp,    0.62517_wp,    0.49671_wp   ]
  real(wp), parameter :: PW92_FZ20_0 = 1.709921_wp
  real(wp), parameter :: PW92_FZ20_1 = 1.709920934161365617563962776245_wp ! 4/(9*(2^(1/3)-1))

  ! VWN5 LDA correlation (Vosko, Wilk, Nusair, Can. J. Phys. 58, 1200 (1980))
  real(wp), parameter :: VWN_A(3)  = [ 0.0310907_wp, 0.01554535_wp, -1.0_wp/(6.0_wp*PI*PI) ]
  real(wp), parameter :: VWN_B(3)  = [ 3.72744_wp,   7.06042_wp,     1.13107_wp   ]
  real(wp), parameter :: VWN_C(3)  = [ 12.9352_wp,   18.0578_wp,     13.0045_wp   ]
  real(wp), parameter :: VWN_X0(3) = [-0.10498_wp,  -0.32500_wp,    -0.0047584_wp ]

  ! PZ81 LDA correlation (Perdew & Zunger, PRB 23, 5048 (1981)) -- base of P86
  real(wp), parameter :: PZ_GAM(2) = [-0.1423_wp, -0.0843_wp ]
  real(wp), parameter :: PZ_B1(2)  = [ 1.0529_wp,  1.3981_wp ]
  real(wp), parameter :: PZ_B2(2)  = [ 0.3334_wp,  0.2611_wp ]
  real(wp), parameter :: PZ_A(2)   = [ 0.0311_wp,  0.01555_wp ]
  real(wp), parameter :: PZ_B(2)   = [-0.048_wp,  -0.0269_wp ]
  real(wp), parameter :: PZ_C(2)   = [ 0.0020_wp,  0.0007_wp ]
  real(wp), parameter :: PZ_D(2)   = [-0.0116_wp, -0.0048_wp ]

  ! B97 (Becke, JCP 107, 8554 (1997))
  real(wp), parameter :: B97_CX(5)  = [ 0.8094_wp, 0.5073_wp,  0.7481_wp, 0.0_wp, 0.0_wp ]
  real(wp), parameter :: B97_CSS(5) = [ 0.1737_wp, 2.3487_wp, -2.4868_wp, 0.0_wp, 0.0_wp ]
  real(wp), parameter :: B97_CAB(5) = [ 0.9454_wp, 0.7471_wp, -4.5961_wp, 0.0_wp, 0.0_wp ]

  ! HCTH/407 (Boese & Handy, JCP 114, 5497 (2001))
  real(wp), parameter :: HCTH407_CX(5)  = [ 1.08184_wp,  -0.518339_wp,  3.42562_wp, -2.62901_wp,   2.28855_wp ]
  real(wp), parameter :: HCTH407_CSS(5) = [ 1.18777_wp,  -2.40292_wp,   5.61741_wp, -9.17923_wp,   6.24798_wp ]
  real(wp), parameter :: HCTH407_CAB(5) = [ 0.589076_wp,  4.42374_wp, -19.2218_wp,  42.5721_wp,  -42.0052_wp  ]

  ! wB97X-D (Chai & Head-Gordon, PCCP 10, 6615 (2008); omega=0.2, c_SR_HF=0.222036, c_LR_HF=1.0)
  real(wp), parameter :: WB97XD_OMEGA  = 0.2_wp
  real(wp), parameter :: WB97XD_CX(5)  = [ 7.77964e-1_wp,  6.61160e-1_wp,  5.74541e-1_wp, -5.25671_wp,    1.16386e1_wp ]
  real(wp), parameter :: WB97XD_CSS(5) = [ 1.00000_wp,    -6.90539_wp,     3.13343e1_wp,  -5.10533e1_wp,  2.64423e1_wp ]
  real(wp), parameter :: WB97XD_CAB(5) = [ 1.00000_wp,     1.79413_wp,    -1.20477e1_wp,   1.40847e1_wp, -8.50809_wp   ]

  ! B97M-rV / B97M-V semilocal XC (Mardirossian & Head-Gordon, JCP 142, 074111 (2015); JPCL 8, 35 (2017))
  real(wp), parameter :: B97MV_CX(5)   = [ 1.000_wp,  1.308_wp,  1.901_wp,   0.416_wp,   3.070_wp  ]
  integer,  parameter :: B97MV_NX(5)   = [ 0, 0, 0, 1, 1 ]
  integer,  parameter :: B97MV_MX(5)   = [ 0, 1, 2, 0, 1 ]
  real(wp), parameter :: B97MV_CSS(5)  = [ 1.000_wp, -1.855_wp, -5.668_wp, -20.497_wp, -20.364_wp ]
  integer,  parameter :: B97MV_NSS(5)  = [ 0, 0, 1, 3, 4 ]
  integer,  parameter :: B97MV_MSS(5)  = [ 0, 2, 0, 2, 2 ]
  real(wp), parameter :: B97MV_COS(5)  = [ 1.000_wp,  1.573_wp, -6.298_wp,   2.535_wp,  -6.427_wp ]
  integer,  parameter :: B97MV_NOS(5)  = [ 0, 0, 0, 1, 3 ]
  integer,  parameter :: B97MV_MOS(5)  = [ 0, 1, 3, 0, 2 ]

  ! wB97M-V semilocal XC (Mardirossian & Head-Gordon, JCP 144, 214110 (2016); omega=0.3, c_SR_HF=0.15, c_LR_HF=1.0)
  real(wp), parameter :: WB97MV_OMEGA  = 0.3_wp
  real(wp), parameter :: WB97MV_CX(3)  = [ 0.85_wp,  1.007_wp,  0.259_wp ]
  integer,  parameter :: WB97MV_NX(3)  = [ 0, 0, 1 ]
  integer,  parameter :: WB97MV_MX(3)  = [ 0, 1, 0 ]
  real(wp), parameter :: WB97MV_CSS(5) = [ 0.443_wp, -1.437_wp, -4.535_wp, -3.39_wp,   4.278_wp ]
  integer,  parameter :: WB97MV_NSS(5) = [ 0, 0, 1, 2, 4 ]
  integer,  parameter :: WB97MV_MSS(5) = [ 0, 4, 0, 0, 3 ]
  real(wp), parameter :: WB97MV_COS(6) = [ 1.0_wp,    1.358_wp,  2.924_wp, -8.812_wp, -1.39_wp, 9.142_wp ]
  integer,  parameter :: WB97MV_NOS(6) = [ 0, 1, 2, 2, 6, 6 ]
  integer,  parameter :: WB97MV_MOS(6) = [ 0, 0, 0, 1, 0, 1 ]

  ! TPSS (Tao, Perdew, Staroverov, Scuseria, PRL 91, 146401 (2003))
  real(wp), parameter :: TPSS_X_B = 0.40_wp, TPSS_X_C = 1.59096_wp, TPSS_X_E = 1.537_wp
  real(wp), parameter :: TPSS_X_KAPPA = 0.8040_wp, TPSS_X_MU = 0.21951_wp
  real(wp), parameter :: TPSS_C_D = 2.8_wp
  real(wp), parameter :: TPSS_C_C0(4) = [ 0.53_wp, 0.87_wp, 0.50_wp, 2.26_wp ]

  ! revTPSS (Perdew et al., PRL 103, 026403 (2009); Erratum PRL 106, 179902 (2011))
  real(wp), parameter :: REVTPSS_X_B = 0.40_wp, REVTPSS_X_C = 2.35203946_wp, REVTPSS_X_E = 2.16769874_wp
  real(wp), parameter :: REVTPSS_X_KAPPA = 0.804_wp, REVTPSS_X_MU = 0.14_wp
  real(wp), parameter :: REVTPSS_C_D = 2.8_wp
  real(wp), parameter :: REVTPSS_C_C0(4) = [ 0.59_wp, 0.9269_wp, 0.6225_wp, 2.1540_wp ]

  ! r2SCAN (Furness et al., JPCL 11, 8208 (2020); Erratum JPCL 11, 9248 (2020))
  real(wp), parameter :: R2SCAN_ETA  = 0.001_wp
  real(wp), parameter :: R2SCAN_DP2  = 0.361_wp
  real(wp), parameter :: R2SCAN_C1X  = 0.667_wp, R2SCAN_C2X = 0.8_wp, R2SCAN_DX = 1.24_wp, R2SCAN_K1 = 0.065_wp
  real(wp), parameter :: R2SCAN_C1C  = 0.64_wp,  R2SCAN_C2C = 1.5_wp, R2SCAN_DC = 0.7_wp
  real(wp), parameter :: SCAN_A1     = 4.9479_wp, SCAN_H0X = 1.174_wp
  real(wp), parameter :: SCAN_B1C    = 0.0285764_wp, SCAN_B2C = 0.0889_wp, SCAN_B3C = 0.125541_wp
  real(wp), parameter :: SCAN_CHI_INF = 0.12802585262625815_wp
  real(wp), parameter :: SCAN_G_CNST  = 2.363_wp

  ! M06-2X (Zhao & Truhlar, Theor. Chem. Acc. 120, 215 (2008); 54% HF exchange excluded)
  real(wp), parameter :: M062X_XA(12) = [ &
     4.600000e-1_wp, -2.206052e-1_wp, -9.431788e-2_wp,  2.164494_wp, &
    -2.556466_wp,    -1.422133e1_wp,   1.555044e1_wp,   3.598078e1_wp, &
    -2.722754e1_wp,  -3.924093e1_wp,   1.522808e1_wp,   1.522227e1_wp ]
  real(wp), parameter :: M062X_GAMMA_SS = 0.06_wp, M062X_GAMMA_AB = 0.0031_wp
  real(wp), parameter :: M062X_ALPHA_SS = 0.00515088_wp, M062X_ALPHA_AB = 0.00304966_wp
  real(wp), parameter :: M062X_CSS(5) = [ &
     3.097855e-1_wp, -5.528642_wp,  1.347420e1_wp, -3.213623e1_wp,  2.846742e1_wp ]
  real(wp), parameter :: M062X_CAB(5) = [ &
     8.833596e-1_wp,  3.357972e1_wp, -7.043548e1_wp, 4.978271e1_wp, -1.852891e1_wp ]
  real(wp), parameter :: M062X_DSS(6) = [ &
     6.902145e-1_wp,  9.847204e-2_wp, 2.214797e-1_wp, -1.968264e-3_wp, -6.775479e-3_wp, 0.0_wp ]
  real(wp), parameter :: M062X_DAB(6) = [ &
     1.166404e-1_wp, -9.120847e-2_wp, -6.726189e-2_wp, 6.720580e-5_wp,  8.448011e-4_wp, 0.0_wp ]
  real(wp), parameter :: M062X_FERMI_D_CNST = 1.0e-10_wp

  ! MN15-L (Yu, He, Truhlar, JCTC 12, 1280 (2016))
  real(wp), parameter :: MN15L_XC(40) = [ &
     0.670864162_wp, -0.822003903_wp, -1.022407046_wp,  1.689460986_wp, -0.00562032_wp,  -0.110293849_wp, &
     0.972245178_wp, -6.697641991_wp, -4.322814495_wp, -6.786641376_wp, -5.687461462_wp, &
     9.419643818_wp, 11.83939406_wp,   5.086951311_wp,  4.302369948_wp, &
    -8.07344065_wp,   2.429988978_wp, 11.09485698_wp, &
     1.247333909_wp,  3.700485291_wp,  0.867791614_wp, -0.591190518_wp, -0.295305435_wp, &
    -5.825759145_wp,  2.537532196_wp,  3.143390933_wp,  2.939126332_wp, &
     0.599342114_wp,  2.241702738_wp,  2.035713838_wp, &
    -1.525344043_wp, -2.325875691_wp,  1.141940663_wp, -1.563165026_wp, &
     7.882032871_wp, 11.93400684_wp,   9.852928303_wp, &
     0.584030245_wp, -0.720941131_wp, -2.836037078_wp ]
  real(wp), parameter :: MN15L_CA(12) = [ &
     0.952058087_wp, -0.756954364_wp,  5.677396094_wp, -5.017104782_wp, -5.10654071_wp,  -4.812053335_wp, &
     3.397640087_wp,  1.980041517_wp, 10.1231046_wp,    0.0_wp,          0.0_wp,          0.0_wp ]
  real(wp), parameter :: MN15L_CB(12) = [ &
     0.819504932_wp, -7.689358913_wp, -0.70532663_wp,  -0.600096421_wp, 11.03332527_wp,   5.861969337_wp, &
     8.913865465_wp,  5.74529876_wp,   4.254880837_wp,  0.0_wp,          0.0_wp,          0.0_wp ]

  ! MN15 (Yu, He, Li, Truhlar, Chem. Sci. 7, 5032 (2016); 44% HF exchange excluded)
  real(wp), parameter :: MN15_XC(40) = [ &
     0.073852235_wp, -0.839976156_wp, -3.082660125_wp, -1.02881285_wp,  -0.811697255_wp, -0.063404387_wp, &
     2.54805518_wp,  -5.031578906_wp,  0.31702159_wp,   2.981868205_wp, -0.749503735_wp, &
     0.231825661_wp,  1.261961411_wp,  1.665920815_wp,  7.483304941_wp, &
    -2.544245723_wp,  1.384720031_wp,  6.902569885_wp, &
     1.657399451_wp,  2.98526709_wp,   6.89391326_wp,   2.489813993_wp,  1.454724691_wp, &
    -5.054324071_wp,  2.35273334_wp,   1.299104132_wp,  1.203168217_wp, &
     0.121595877_wp,  8.048348238_wp, 21.91203659_wp, &
    -1.852335832_wp, -3.4722735_wp,   -1.564591493_wp, -2.29578769_wp, &
     3.666482991_wp, 10.87074639_wp,   9.696691388_wp, &
     0.630701064_wp, -0.505825216_wp, -3.562354535_wp ]
  real(wp), parameter :: MN15_CA(12) = [ &
     1.093250748_wp, -0.269735037_wp,  6.368997613_wp, -0.245337101_wp, -1.587103441_wp,  0.124698862_wp, &
     1.605819855_wp,  0.466206031_wp,  3.484978654_wp,  0.0_wp,          0.0_wp,          0.0_wp ]
  real(wp), parameter :: MN15_CB(12) = [ &
     1.427424993_wp, -3.57883682_wp,   7.398727547_wp,  3.927810559_wp,  2.789804639_wp,  4.988320462_wp, &
     3.079464318_wp,  3.521636859_wp,  4.769671992_wp,  0.0_wp,          0.0_wp,          0.0_wp ]

  !=============================================================================
  ! 2nd-Order Forward-Mode Automatic Differentiation Types (j3: 3-var, j7: 7-var)
  ! Upper-triangular Hessian indexing:
  !   j3: h(1)=11, h(2)=12, h(3)=13, h(4)=22, h(5)=23, h(6)=33
  !   j7: k = (i-1)*7 - (i*(i-1))/2 + j   for 1 <= i <= j <= 7
  !=============================================================================
  type :: j3
    real(wp) :: v
    real(wp) :: g(3)
    real(wp) :: h(6)
  end type j3

  type :: j7
    real(wp) :: v
    real(wp) :: g(7)
    real(wp) :: h(28)
  end type j7

  interface operator(+)
    module procedure j3_add_jj, j3_add_jr, j3_add_rj
    module procedure j7_add_jj, j7_add_jr, j7_add_rj
  end interface
  interface operator(-)
    module procedure j3_neg, j3_sub_jj, j3_sub_jr, j3_sub_rj
    module procedure j7_neg, j7_sub_jj, j7_sub_jr, j7_sub_rj
  end interface
  interface operator(*)
    module procedure j3_mul_jj, j3_mul_jr, j3_mul_rj
    module procedure j7_mul_jj, j7_mul_jr, j7_mul_rj
  end interface
  interface operator(/)
    module procedure j3_div_jj, j3_div_jr, j3_div_rj
    module procedure j7_div_jj, j7_div_jr, j7_div_rj
  end interface
  interface operator(**)
    module procedure j3_powi, j7_powi
  end interface

contains

  !=============================================================================
  ! Section 1: Metadata & Selector Utilities
  !=============================================================================
  !-----------------------------------------------------------------------------
  ! DFTxc_info: Returns metadata for any public functional ID (name, family
  !   LDA/GGA/MGGA, kind X/C/XC, and hybrid HF short-range/long-range/omega).
  !-----------------------------------------------------------------------------
  pure subroutine DFTxc_info(func_id, name, family, kind_xc, hf_sr, hf_lr, omega)
    integer, intent(in) :: func_id
    character(len=*), intent(out), optional :: name
    integer, intent(out), optional :: family, kind_xc
    real(wp), intent(out), optional :: hf_sr, hf_lr, omega
    character(len=24) :: nm
    integer :: fam, knd
    real(wp) :: hsr, hlr, om

    nm = 'UNKNOWN'; fam = 0; knd = 0; hsr = 0.0_wp; hlr = 0.0_wp; om = 0.0_wp
    select case (func_id)
    case (XC_X_LDA);      nm='LDA_X';      fam=XC_FAMILY_LDA;  knd=XC_KIND_X
    case (XC_X_B88);      nm='B88_X';      fam=XC_FAMILY_GGA;  knd=XC_KIND_X
    case (XC_X_PBE);      nm='PBE_X';      fam=XC_FAMILY_GGA;  knd=XC_KIND_X
    case (XC_X_PW91);     nm='PW91_X';     fam=XC_FAMILY_GGA;  knd=XC_KIND_X
    case (XC_X_TPSS);     nm='TPSS_X';     fam=XC_FAMILY_MGGA; knd=XC_KIND_X
    case (XC_X_REVTPSS);  nm='revTPSS_X';  fam=XC_FAMILY_MGGA; knd=XC_KIND_X
    case (XC_X_R2SCAN);   nm='r2SCAN_X';   fam=XC_FAMILY_MGGA; knd=XC_KIND_X
    case (XC_X_MN15L);    nm='MN15-L_X';   fam=XC_FAMILY_MGGA; knd=XC_KIND_X
    case (XC_X_B97);      nm='B97_X';      fam=XC_FAMILY_GGA;  knd=XC_KIND_X;  hsr=0.1943_wp;   hlr=0.1943_wp
    case (XC_X_HCTH407);  nm='HCTH407_X';  fam=XC_FAMILY_GGA;  knd=XC_KIND_X
    case (XC_X_B97MRV);   nm='B97M-rV_X';  fam=XC_FAMILY_MGGA; knd=XC_KIND_X
    case (XC_X_WB97XD);   nm='wB97X-D_X';  fam=XC_FAMILY_GGA;  knd=XC_KIND_X;  hsr=0.222036_wp; hlr=1.0_wp; om=0.2_wp
    case (XC_X_WB97MV);   nm='wB97M-V_X';  fam=XC_FAMILY_MGGA; knd=XC_KIND_X;  hsr=0.15_wp;     hlr=1.0_wp; om=0.3_wp
    case (XC_X_M062X);    nm='M06-2X_X';   fam=XC_FAMILY_MGGA; knd=XC_KIND_X;  hsr=0.54_wp;     hlr=0.54_wp
    case (XC_X_MN15);     nm='MN15_X';     fam=XC_FAMILY_MGGA; knd=XC_KIND_X;  hsr=0.44_wp;     hlr=0.44_wp

    case (XC_C_VWN5);     nm='VWN5_C';     fam=XC_FAMILY_LDA;  knd=XC_KIND_C
    case (XC_C_P86);      nm='P86_C';      fam=XC_FAMILY_GGA;  knd=XC_KIND_C
    case (XC_C_LYP);      nm='LYP_C';      fam=XC_FAMILY_GGA;  knd=XC_KIND_C
    case (XC_C_PW91);     nm='PW91_C';     fam=XC_FAMILY_GGA;  knd=XC_KIND_C
    case (XC_C_PBE);      nm='PBE_C';      fam=XC_FAMILY_GGA;  knd=XC_KIND_C
    case (XC_C_TPSS);     nm='TPSS_C';     fam=XC_FAMILY_MGGA; knd=XC_KIND_C
    case (XC_C_REVTPSS);  nm='revTPSS_C';  fam=XC_FAMILY_MGGA; knd=XC_KIND_C
    case (XC_C_R2SCAN);   nm='r2SCAN_C';   fam=XC_FAMILY_MGGA; knd=XC_KIND_C
    case (XC_C_MN15L);    nm='MN15-L_C';   fam=XC_FAMILY_MGGA; knd=XC_KIND_C
    case (XC_C_B97);      nm='B97_C';      fam=XC_FAMILY_GGA;  knd=XC_KIND_C
    case (XC_C_HCTH407);  nm='HCTH407_C';  fam=XC_FAMILY_GGA;  knd=XC_KIND_C
    case (XC_C_B97MRV);   nm='B97M-rV_C';  fam=XC_FAMILY_MGGA; knd=XC_KIND_C
    case (XC_C_WB97XD);   nm='wB97X-D_C';  fam=XC_FAMILY_GGA;  knd=XC_KIND_C
    case (XC_C_WB97MV);   nm='wB97M-V_C';  fam=XC_FAMILY_MGGA; knd=XC_KIND_C
    case (XC_C_M062X);    nm='M06-2X_C';   fam=XC_FAMILY_MGGA; knd=XC_KIND_C
    case (XC_C_MN15);     nm='MN15_C';     fam=XC_FAMILY_MGGA; knd=XC_KIND_C

    case (XC_XC_SVWN5);   nm='SVWN5';      fam=XC_FAMILY_LDA;  knd=XC_KIND_XC
    case (XC_XC_BP86);    nm='BP86';       fam=XC_FAMILY_GGA;  knd=XC_KIND_XC
    case (XC_XC_BLYP);    nm='BLYP';       fam=XC_FAMILY_GGA;  knd=XC_KIND_XC
    case (XC_XC_BPW91);   nm='BPW91';      fam=XC_FAMILY_GGA;  knd=XC_KIND_XC
    case (XC_XC_PBE);     nm='PBE';        fam=XC_FAMILY_GGA;  knd=XC_KIND_XC
    case (XC_XC_PW91);    nm='PW91';       fam=XC_FAMILY_GGA;  knd=XC_KIND_XC
    case (XC_XC_B97);     nm='B97';        fam=XC_FAMILY_GGA;  knd=XC_KIND_XC; hsr=0.1943_wp;   hlr=0.1943_wp
    case (XC_XC_HCTH407); nm='HCTH/407';   fam=XC_FAMILY_GGA;  knd=XC_KIND_XC
    case (XC_XC_TPSS);    nm='TPSS';       fam=XC_FAMILY_MGGA; knd=XC_KIND_XC
    case (XC_XC_REVTPSS); nm='revTPSS';    fam=XC_FAMILY_MGGA; knd=XC_KIND_XC
    case (XC_XC_R2SCAN);  nm='r2SCAN';     fam=XC_FAMILY_MGGA; knd=XC_KIND_XC
    case (XC_XC_MN15L);   nm='MN15-L';     fam=XC_FAMILY_MGGA; knd=XC_KIND_XC
    case (XC_XC_B97MRV);  nm='B97M-rV';    fam=XC_FAMILY_MGGA; knd=XC_KIND_XC
    case (XC_XC_WB97XD);  nm='wB97X-D';    fam=XC_FAMILY_GGA;  knd=XC_KIND_XC; hsr=0.222036_wp; hlr=1.0_wp; om=0.2_wp
    case (XC_XC_WB97MV);  nm='wB97M-V';    fam=XC_FAMILY_MGGA; knd=XC_KIND_XC; hsr=0.15_wp;     hlr=1.0_wp; om=0.3_wp
    case (XC_XC_M062X);   nm='M06-2X';     fam=XC_FAMILY_MGGA; knd=XC_KIND_XC; hsr=0.54_wp;     hlr=0.54_wp
    case (XC_XC_MN15);    nm='MN15';       fam=XC_FAMILY_MGGA; knd=XC_KIND_XC; hsr=0.44_wp;     hlr=0.44_wp
    end select

    if (present(name))    name    = trim(nm)
    if (present(family))  family  = fam
    if (present(kind_xc)) kind_xc = knd
    if (present(hf_sr))   hf_sr   = hsr
    if (present(hf_lr))   hf_lr   = hlr
    if (present(omega))   omega   = om
  end subroutine DFTxc_info

  !-----------------------------------------------------------------------------
  ! DFTxc_is_mgga: Returns .true. if func_id belongs to the meta-GGA family
  !   (requires kinetic energy density tau), .false. otherwise.
  !-----------------------------------------------------------------------------
  pure logical function DFTxc_is_mgga(func_id)
    integer, intent(in) :: func_id
    integer :: fam
    call DFTxc_info(func_id, family=fam)
    DFTxc_is_mgga = (fam == XC_FAMILY_MGGA)
  end function DFTxc_is_mgga

  !-----------------------------------------------------------------------------
  ! DFTxc_sel_to_id: Maps Multiwfn's legacy/extended integer selector iDFTxcsel
  !   (0..7 X, 30..38 C, 70..72 XC, 80..88 X+C pairs) to module DFTxc func_id.
  !   Sets ierr = 0 on success, ierr = 1 for unsupported selector values.
  !-----------------------------------------------------------------------------
  pure subroutine DFTxc_sel_to_id(iDFTxcsel, func_id, ierr)
    integer, intent(in)  :: iDFTxcsel
    integer, intent(out) :: func_id, ierr
    ierr = 0
    select case (iDFTxcsel)
    ! Exchange (0..7)
    case (0);  func_id = XC_X_LDA
    case (1);  func_id = XC_X_B88
    case (2);  func_id = XC_X_PBE
    case (3);  func_id = XC_X_PW91
    case (4);  func_id = XC_X_TPSS
    case (5);  func_id = XC_X_REVTPSS
    case (6);  func_id = XC_X_R2SCAN
    case (7);  func_id = XC_X_MN15L
    ! Correlation (30..38)
    case (30); func_id = XC_C_VWN5
    case (31); func_id = XC_C_P86
    case (32); func_id = XC_C_LYP
    case (33); func_id = XC_C_PW91
    case (34); func_id = XC_C_PBE
    case (35); func_id = XC_C_TPSS
    case (36); func_id = XC_C_REVTPSS
    case (37); func_id = XC_C_R2SCAN
    case (38); func_id = XC_C_MN15L
    ! Combined empirical XC (70..72)
    case (70); func_id = XC_XC_B97
    case (71); func_id = XC_XC_HCTH407
    case (72); func_id = XC_XC_MN15L
    ! Combined X+C pairs (80..88)
    case (80); func_id = XC_XC_SVWN5
    case (81); func_id = XC_XC_BP86
    case (82); func_id = XC_XC_BLYP
    case (83); func_id = XC_XC_BPW91
    case (84); func_id = XC_XC_PBE
    case (85); func_id = XC_XC_PW91
    case (86); func_id = XC_XC_TPSS
    case (87); func_id = XC_XC_REVTPSS
    case (88); func_id = XC_XC_R2SCAN
    case default
      func_id = -1
      ierr = 1
    end select
  end subroutine DFTxc_sel_to_id

  !=============================================================================
  ! Section 2: Precision-Hardened Scalar Helpers
  !=============================================================================
  !-----------------------------------------------------------------------------
  ! sc_expm1: Precision-hardened exp(x) - 1 using a 6-term Taylor series for
  !   |x| < 1e-4 to avoid catastrophic cancellation near x = 0.
  !-----------------------------------------------------------------------------
  pure real(wp) function sc_expm1(x) result(res)
    real(wp), intent(in) :: x
    if (abs(x) < 1.0e-3_wp) then
      res = x*(1.0_wp + x*(0.5_wp + x*(1.0_wp/6.0_wp + x*(1.0_wp/24.0_wp + &
            x*(1.0_wp/120.0_wp + x/720.0_wp)))))
    else
      res = exp(x) - 1.0_wp
    end if
  end function sc_expm1

  !-----------------------------------------------------------------------------
  ! sc_log1p: Precision-hardened log(1 + x) using a 7-term Taylor series for
  !   |x| < 1e-4 to avoid catastrophic cancellation near x = 0.
  !-----------------------------------------------------------------------------
  pure real(wp) function sc_log1p(x) result(res)
    real(wp), intent(in) :: x
    real(wp) :: u
    if (abs(x) < 1.0e-3_wp) then
      res = x*(1.0_wp + x*(-0.5_wp + x*(1.0_wp/3.0_wp + x*(-0.25_wp + &
            x*(0.2_wp - x/6.0_wp)))))
    else
      u = 1.0_wp + x
      res = log(u)
    end if
  end function sc_log1p

  ! Compute f = sqrt(p) * asinh(c * sqrt(p)) and its d/dp, d2/dp2 for p >= 0
  !-----------------------------------------------------------------------------
  ! eval_x_asinh_cx: Computes f(p) = sqrt(p) * asinh(c * sqrt(p)) and its exact
  !   1st and 2nd derivatives w.r.t. p = x^2 (or s^2). Uses a small-p Taylor
  !   series for c^2*p < 1e-6 so derivatives remain nonsingular as p -> 0.
  !   Used by B88 (c = 1) and PW91 (c = 7.7956) exchange functionals.
  !-----------------------------------------------------------------------------
  pure subroutine eval_x_asinh_cx(c, p, val, d1, d2)
    real(wp), intent(in)  :: c, p
    real(wp), intent(out) :: val, d1, d2
    real(wp) :: c2, q, y, r, A, fq, dfq, d2fq
    real(wp), parameter :: a1 =  1.0_wp,          a2 = -1.0_wp/6.0_wp
    real(wp), parameter :: a3 =  3.0_wp/40.0_wp,  a4 = -5.0_wp/112.0_wp
    real(wp), parameter :: a5 =  35.0_wp/1152.0_wp, a6 = -63.0_wp/2816.0_wp
    real(wp), parameter :: a7 =  231.0_wp/13312.0_wp, a8 = -143.0_wp/10240.0_wp
    real(wp), parameter :: a9 =  6435.0_wp/557056.0_wp

    c2 = c * c
    q  = max(c2 * p, 0.0_wp)
    if (q < 1.0e-2_wp) then
      fq   = q*(a1 + q*(a2 + q*(a3 + q*(a4 + q*(a5 + q*(a6 + q*(a7 + q*(a8 + q*a9))))))))
      dfq  = a1 + q*(2.0_wp*a2 + q*(3.0_wp*a3 + q*(4.0_wp*a4 + q*(5.0_wp*a5 + &
             q*(6.0_wp*a6 + q*(7.0_wp*a7 + q*(8.0_wp*a8 + q*9.0_wp*a9)))))))
      d2fq = 2.0_wp*a2 + q*(6.0_wp*a3 + q*(12.0_wp*a4 + q*(20.0_wp*a5 + &
             q*(30.0_wp*a6 + q*(42.0_wp*a7 + q*(56.0_wp*a8 + q*72.0_wp*a9))))))
    else
      y = sqrt(q)
      r = sqrt(1.0_wp + q)
      A = log(y + r)
      fq   = y * A
      dfq  = 0.5_wp * (A / y + 1.0_wp / r)
      d2fq = 0.25_wp * ((y / r - A) / (q * y) - 1.0_wp / (r * r * r))
    end if
    val = fq / c
    d1  = c * dfq
    d2  = (c2 * c) * d2fq
  end subroutine eval_x_asinh_cx

  ! Short-range erf attenuation F(a) and dF/da, d2F/da2 for a >= 0
  ! F(a) = 1 - (8/3)a [ sqrt(pi) erf(1/(2a)) + (2a - 4a^3) exp(-1/(4a^2)) - 3a + 4a^3 ]
  !-----------------------------------------------------------------------------
  ! eval_attenuation_erf: Computes the short-range erf-attenuated LDA exchange
  !   factor F_SR(a) = 1 - (8/3)*a*[sqrt(pi)*erf(1/(2a)) + (2a - 4a^3)*exp(-1/(4a^2))
  !   - 3a + 4a^3] (Toulouse/Chai-Head-Gordon) and its 1st & 2nd derivatives w.r.t. a.
  !   Uses asymptotic expansions at small a (< 1e-5) and large a (> 100).
  !   Used by wB97X-D (omega = 0.2) and wB97M-V (omega = 0.3).
  !-----------------------------------------------------------------------------
  pure subroutine eval_attenuation_erf(a, val, d1, d2)
    real(wp), intent(in)  :: a
    real(wp), intent(out) :: val, d1, d2
    real(wp) :: q, e, em1, s, term, cn, qn
    integer :: n

    if (a <= 1.0e-6_wp) then
      val = 1.0_wp - (8.0_wp/3.0_wp)*SQRT_PI*a + 8.0_wp*a*a - (32.0_wp/3.0_wp)*a**4
      d1  = -(8.0_wp/3.0_wp)*SQRT_PI + 16.0_wp*a - (128.0_wp/3.0_wp)*a**3
      d2  = 16.0_wp - 128.0_wp*a*a
    else if (a < 0.7_wp) then
      q   = 0.25_wp / (a * a)
      e   = exp(-q)
      em1 = sc_expm1(-q)
      s   = SQRT_PI * erf(0.5_wp / a)
      val = 1.0_wp - (8.0_wp/3.0_wp)*a*(s + 2.0_wp*a*(em1 - (2.0_wp*a*a*em1 + 0.5_wp)))
      d1  = -(8.0_wp/3.0_wp)*s + 16.0_wp*a*(1.0_wp - e/3.0_wp) - (128.0_wp/3.0_wp)*(a**3)*(-em1)
      d2  = 16.0_wp*(1.0_wp + e) - 128.0_wp*a*a*(-em1)
    else
      ! Exact convergent series: F(a) = sum_{n=1}^\infty 2*(-1)^(n-1) / ((n+2)!*(2n+1)) * q^n, q = 1/(4a^2)
      q   = 0.25_wp / (a * a)
      val = 0.0_wp
      d1  = 0.0_wp
      d2  = 0.0_wp
      cn  = 1.0_wp / 3.0_wp ! 2 / 3!
      qn  = q
      do n = 1, 30
        term = cn / real(2*n + 1, wp) * qn
        val  = val + term
        d1   = d1  - real(2*n, wp) * term
        d2   = d2  + real(2*n * (2*n + 1), wp) * term
        if (abs(term) < 1.0e-18_wp * max(abs(val), 1.0e-300_wp)) exit
        cn = -cn / real(n + 3, wp)
        qn = qn * q
      end do
      d1 = d1 / a
      d2 = d2 / (a * a)
    end if
  end subroutine eval_attenuation_erf

  ! SCAN / r2SCAN gx(p) = 1 - exp(-a1 / p^(1/4)) and d/dp, d2/dp2 for p >= 0
  !-----------------------------------------------------------------------------
  ! eval_scan_gx: Computes the SCAN / r2SCAN exchange damping factor
  !   g_x(p) = 1 - exp(-SCAN_A1 / p^(1/4)) and its exact 1st & 2nd derivatives
  !   w.r.t. p = s^2 (smoothly zeroed as p -> 0 to avoid overflow in 1/p^(1/4)).
  !-----------------------------------------------------------------------------
  pure subroutine eval_scan_gx(p, val, d1, d2)
    real(wp), intent(in)  :: p
    real(wp), intent(out) :: val, d1, d2
    real(wp) :: p14, z, e
    if (p <= 1.0e-10_wp) then
      val = 1.0_wp; d1 = 0.0_wp; d2 = 0.0_wp
    else
      p14 = sqrt(sqrt(p))
      z   = SCAN_A1 / p14
      if (z > 700.0_wp) then
        val = 1.0_wp; d1 = 0.0_wp; d2 = 0.0_wp
      else
        e   = exp(-z)
        val = -sc_expm1(-z)
        d1  = -0.25_wp * z * e / p
        d2  = 0.0625_wp * z * e * (5.0_wp - z) / (p * p)
      end if
    end if
  end subroutine eval_scan_gx

  !=============================================================================
  ! Section 3: 3-Variable 2nd-Order AD (j3) Operators & Primitives (ideriv=2)
  !   Provides elementary arithmetic (+,-,*,/,**) and transcendental functions
  !   (sqrt, exp, expm1, log, log1p, atan, etc.) propagating value, 3-component
  !   gradient, and 6-component symmetric Hessian for RKS and 1-spin kernels.
  !=============================================================================
  pure type(j3) function j3_const(c) result(r)
    real(wp), intent(in) :: c
    r%v = c; r%g = 0.0_wp; r%h = 0.0_wp
  end function j3_const

  pure type(j3) function j3_var(c, idx) result(r)
    real(wp), intent(in) :: c
    integer, intent(in)  :: idx
    r%v = c; r%g = 0.0_wp; r%h = 0.0_wp
    r%g(idx) = 1.0_wp
  end function j3_var

  pure type(j3) function j3_chain(u, fv, df, d2f) result(r)
    type(j3), intent(in) :: u
    real(wp), intent(in) :: fv, df, d2f
    r%v = fv
    r%g = df * u%g
    r%h(1) = df * u%h(1) + d2f * u%g(1) * u%g(1)
    r%h(2) = df * u%h(2) + d2f * u%g(1) * u%g(2)
    r%h(3) = df * u%h(3) + d2f * u%g(1) * u%g(3)
    r%h(4) = df * u%h(4) + d2f * u%g(2) * u%g(2)
    r%h(5) = df * u%h(5) + d2f * u%g(2) * u%g(3)
    r%h(6) = df * u%h(6) + d2f * u%g(3) * u%g(3)
  end function j3_chain

  pure type(j3) function j3_neg(a) result(r)
    type(j3), intent(in) :: a
    r%v = -a%v; r%g = -a%g; r%h = -a%h
  end function j3_neg

  pure type(j3) function j3_add_jj(a, b) result(r)
    type(j3), intent(in) :: a, b
    r%v = a%v + b%v; r%g = a%g + b%g; r%h = a%h + b%h
  end function j3_add_jj

  pure type(j3) function j3_add_jr(a, b) result(r)
    type(j3), intent(in) :: a
    real(wp), intent(in) :: b
    r%v = a%v + b; r%g = a%g; r%h = a%h
  end function j3_add_jr

  pure type(j3) function j3_add_rj(a, b) result(r)
    real(wp), intent(in) :: a
    type(j3), intent(in) :: b
    r%v = a + b%v; r%g = b%g; r%h = b%h
  end function j3_add_rj

  pure type(j3) function j3_sub_jj(a, b) result(r)
    type(j3), intent(in) :: a, b
    r%v = a%v - b%v; r%g = a%g - b%g; r%h = a%h - b%h
  end function j3_sub_jj

  pure type(j3) function j3_sub_jr(a, b) result(r)
    type(j3), intent(in) :: a
    real(wp), intent(in) :: b
    r%v = a%v - b; r%g = a%g; r%h = a%h
  end function j3_sub_jr

  pure type(j3) function j3_sub_rj(a, b) result(r)
    real(wp), intent(in) :: a
    type(j3), intent(in) :: b
    r%v = a - b%v; r%g = -b%g; r%h = -b%h
  end function j3_sub_rj

  pure type(j3) function j3_mul_jj(a, b) result(r)
    type(j3), intent(in) :: a, b
    r%v = a%v * b%v
    r%g = a%v * b%g + b%v * a%g
    r%h(1) = a%v*b%h(1) + b%v*a%h(1) + 2.0_wp*a%g(1)*b%g(1)
    r%h(2) = a%v*b%h(2) + b%v*a%h(2) + a%g(1)*b%g(2) + a%g(2)*b%g(1)
    r%h(3) = a%v*b%h(3) + b%v*a%h(3) + a%g(1)*b%g(3) + a%g(3)*b%g(1)
    r%h(4) = a%v*b%h(4) + b%v*a%h(4) + 2.0_wp*a%g(2)*b%g(2)
    r%h(5) = a%v*b%h(5) + b%v*a%h(5) + a%g(2)*b%g(3) + a%g(3)*b%g(2)
    r%h(6) = a%v*b%h(6) + b%v*a%h(6) + 2.0_wp*a%g(3)*b%g(3)
  end function j3_mul_jj

  pure type(j3) function j3_mul_jr(a, b) result(r)
    type(j3), intent(in) :: a
    real(wp), intent(in) :: b
    r%v = a%v * b; r%g = a%g * b; r%h = a%h * b
  end function j3_mul_jr

  pure type(j3) function j3_mul_rj(a, b) result(r)
    real(wp), intent(in) :: a
    type(j3), intent(in) :: b
    r%v = a * b%v; r%g = a * b%g; r%h = a * b%h
  end function j3_mul_rj

  pure type(j3) function j3_inv(a) result(r)
    type(j3), intent(in) :: a
    real(wp) :: inv1, inv2
    inv1 = 1.0_wp / a%v
    inv2 = inv1 * inv1
    r = j3_chain(a, inv1, -inv2, 2.0_wp * inv2 * inv1)
  end function j3_inv

  pure type(j3) function j3_div_jj(a, b) result(r)
    type(j3), intent(in) :: a, b
    r = j3_mul_jj(a, j3_inv(b))
  end function j3_div_jj

  pure type(j3) function j3_div_jr(a, b) result(r)
    type(j3), intent(in) :: a
    real(wp), intent(in) :: b
    real(wp) :: invb
    invb = 1.0_wp / b
    r%v = a%v * invb; r%g = a%g * invb; r%h = a%h * invb
  end function j3_div_jr

  pure type(j3) function j3_div_rj(a, b) result(r)
    real(wp), intent(in) :: a
    type(j3), intent(in) :: b
    r = j3_mul_rj(a, j3_inv(b))
  end function j3_div_rj

  pure type(j3) function j3_powi(a, n) result(r)
    type(j3), intent(in) :: a
    integer, intent(in)  :: n
    real(wp) :: fv, df, d2f, p
    if (n == 0) then
      r = j3_const(1.0_wp)
    else if (n == 1) then
      r = a
    else if (n == 2) then
      r = j3_chain(a, a%v*a%v, 2.0_wp*a%v, 2.0_wp)
    else if (n == 3) then
      r = j3_chain(a, a%v*a%v*a%v, 3.0_wp*a%v*a%v, 6.0_wp*a%v)
    else
      p   = real(n, wp)
      fv  = a%v**n
      df  = p * (a%v**(n - 1))
      d2f = p * (p - 1.0_wp) * (a%v**(n - 2))
      r   = j3_chain(a, fv, df, d2f)
    end if
  end function j3_powi

  pure type(j3) function j3_pow(a, p) result(r)
    type(j3), intent(in) :: a
    real(wp), intent(in) :: p
    real(wp) :: fv, df, d2f
    fv  = a%v**p
    df  = p * fv / a%v
    d2f = (p - 1.0_wp) * df / a%v
    r   = j3_chain(a, fv, df, d2f)
  end function j3_pow

  pure type(j3) function j3_sqrt(a) result(r)
    type(j3), intent(in) :: a
    real(wp) :: s, df
    s  = sqrt(a%v)
    df = 0.5_wp / s
    r  = j3_chain(a, s, df, -0.5_wp * df / a%v)
  end function j3_sqrt

  pure type(j3) function j3_exp(a) result(r)
    type(j3), intent(in) :: a
    real(wp) :: e
    e = exp(a%v)
    r = j3_chain(a, e, e, e)
  end function j3_exp

  pure type(j3) function j3_expm1(a) result(r)
    type(j3), intent(in) :: a
    real(wp) :: e
    e = exp(a%v)
    r = j3_chain(a, sc_expm1(a%v), e, e)
  end function j3_expm1

  pure type(j3) function j3_log(a) result(r)
    type(j3), intent(in) :: a
    real(wp) :: inv1
    inv1 = 1.0_wp / a%v
    r = j3_chain(a, log(a%v), inv1, -inv1*inv1)
  end function j3_log

  pure type(j3) function j3_log1p(a) result(r)
    type(j3), intent(in) :: a
    real(wp) :: inv1
    inv1 = 1.0_wp / (1.0_wp + a%v)
    r = j3_chain(a, sc_log1p(a%v), inv1, -inv1*inv1)
  end function j3_log1p

  pure type(j3) function j3_atan(a) result(r)
    type(j3), intent(in) :: a
    real(wp) :: d
    d = 1.0_wp / (1.0_wp + a%v * a%v)
    r = j3_chain(a, atan(a%v), d, -2.0_wp * a%v * d * d)
  end function j3_atan

  pure type(j3) function j3_x_asinh_cx(c, p) result(r)
    real(wp), intent(in) :: c
    type(j3), intent(in) :: p
    real(wp) :: fv, df, d2f
    call eval_x_asinh_cx(c, p%v, fv, df, d2f)
    r = j3_chain(p, fv, df, d2f)
  end function j3_x_asinh_cx

  pure type(j3) function j3_attenuation_erf(a) result(r)
    type(j3), intent(in) :: a
    real(wp) :: fv, df, d2f
    call eval_attenuation_erf(a%v, fv, df, d2f)
    r = j3_chain(a, fv, df, d2f)
  end function j3_attenuation_erf

  pure type(j3) function j3_scan_gx(p) result(r)
    type(j3), intent(in) :: p
    real(wp) :: fv, df, d2f
    call eval_scan_gx(p%v, fv, df, d2f)
    r = j3_chain(p, fv, df, d2f)
  end function j3_scan_gx

  !=============================================================================
  ! Section 4: 7-Variable 2nd-Order AD (j7) Operators & Primitives (ideriv=2)
  !   Provides elementary arithmetic (+,-,*,/,**) and transcendental functions
  !   propagating value, 7-component gradient, and 28-component symmetric Hessian
  !   for general two-spin UKS correlation functionals, plus j3->j7 embedding.
  !=============================================================================
  pure type(j7) function j7_const(c) result(r)
    real(wp), intent(in) :: c
    r%v = c; r%g = 0.0_wp; r%h = 0.0_wp
  end function j7_const

  pure type(j7) function j7_var(c, idx) result(r)
    real(wp), intent(in) :: c
    integer, intent(in)  :: idx
    r%v = c; r%g = 0.0_wp; r%h = 0.0_wp
    r%g(idx) = 1.0_wp
  end function j7_var

  pure type(j7) function j7_chain(u, fv, df, d2f) result(r)
    type(j7), intent(in) :: u
    real(wp), intent(in) :: fv, df, d2f
    integer :: i, j, k
    r%v = fv
    r%g = df * u%g
    k = 0
    do i = 1, 7
      do j = i, 7
        k = k + 1
        r%h(k) = df * u%h(k) + d2f * u%g(i) * u%g(j)
      end do
    end do
  end function j7_chain

  pure type(j7) function j7_neg(a) result(r)
    type(j7), intent(in) :: a
    r%v = -a%v; r%g = -a%g; r%h = -a%h
  end function j7_neg

  pure type(j7) function j7_add_jj(a, b) result(r)
    type(j7), intent(in) :: a, b
    r%v = a%v + b%v; r%g = a%g + b%g; r%h = a%h + b%h
  end function j7_add_jj

  pure type(j7) function j7_add_jr(a, b) result(r)
    type(j7), intent(in) :: a
    real(wp), intent(in) :: b
    r%v = a%v + b; r%g = a%g; r%h = a%h
  end function j7_add_jr

  pure type(j7) function j7_add_rj(a, b) result(r)
    real(wp), intent(in) :: a
    type(j7), intent(in) :: b
    r%v = a + b%v; r%g = b%g; r%h = b%h
  end function j7_add_rj

  pure type(j7) function j7_sub_jj(a, b) result(r)
    type(j7), intent(in) :: a, b
    r%v = a%v - b%v; r%g = a%g - b%g; r%h = a%h - b%h
  end function j7_sub_jj

  pure type(j7) function j7_sub_jr(a, b) result(r)
    type(j7), intent(in) :: a
    real(wp), intent(in) :: b
    r%v = a%v - b; r%g = a%g; r%h = a%h
  end function j7_sub_jr

  pure type(j7) function j7_sub_rj(a, b) result(r)
    real(wp), intent(in) :: a
    type(j7), intent(in) :: b
    r%v = a - b%v; r%g = -b%g; r%h = -b%h
  end function j7_sub_rj

  pure type(j7) function j7_mul_jj(a, b) result(r)
    type(j7), intent(in) :: a, b
    integer :: i, j, k
    r%v = a%v * b%v
    r%g = a%v * b%g + b%v * a%g
    k = 0
    do i = 1, 7
      do j = i, 7
        k = k + 1
        r%h(k) = a%v*b%h(k) + b%v*a%h(k) + a%g(i)*b%g(j) + a%g(j)*b%g(i)
      end do
    end do
  end function j7_mul_jj

  pure type(j7) function j7_mul_jr(a, b) result(r)
    type(j7), intent(in) :: a
    real(wp), intent(in) :: b
    r%v = a%v * b; r%g = a%g * b; r%h = a%h * b
  end function j7_mul_jr

  pure type(j7) function j7_mul_rj(a, b) result(r)
    real(wp), intent(in) :: a
    type(j7), intent(in) :: b
    r%v = a * b%v; r%g = a * b%g; r%h = a * b%h
  end function j7_mul_rj

  pure type(j7) function j7_inv(a) result(r)
    type(j7), intent(in) :: a
    real(wp) :: inv1, inv2
    inv1 = 1.0_wp / a%v
    inv2 = inv1 * inv1
    r = j7_chain(a, inv1, -inv2, 2.0_wp * inv2 * inv1)
  end function j7_inv

  pure type(j7) function j7_div_jj(a, b) result(r)
    type(j7), intent(in) :: a, b
    r = j7_mul_jj(a, j7_inv(b))
  end function j7_div_jj

  pure type(j7) function j7_div_jr(a, b) result(r)
    type(j7), intent(in) :: a
    real(wp), intent(in) :: b
    real(wp) :: invb
    invb = 1.0_wp / b
    r%v = a%v * invb; r%g = a%g * invb; r%h = a%h * invb
  end function j7_div_jr

  pure type(j7) function j7_div_rj(a, b) result(r)
    real(wp), intent(in) :: a
    type(j7), intent(in) :: b
    r = j7_mul_rj(a, j7_inv(b))
  end function j7_div_rj

  pure type(j7) function j7_powi(a, n) result(r)
    type(j7), intent(in) :: a
    integer, intent(in)  :: n
    real(wp) :: fv, df, d2f, p
    if (n == 0) then
      r = j7_const(1.0_wp)
    else if (n == 1) then
      r = a
    else if (n == 2) then
      r = j7_chain(a, a%v*a%v, 2.0_wp*a%v, 2.0_wp)
    else if (n == 3) then
      r = j7_chain(a, a%v*a%v*a%v, 3.0_wp*a%v*a%v, 6.0_wp*a%v)
    else
      p   = real(n, wp)
      fv  = a%v**n
      df  = p * (a%v**(n - 1))
      d2f = p * (p - 1.0_wp) * (a%v**(n - 2))
      r   = j7_chain(a, fv, df, d2f)
    end if
  end function j7_powi

  pure type(j7) function j7_pow(a, p) result(r)
    type(j7), intent(in) :: a
    real(wp), intent(in) :: p
    real(wp) :: fv, df, d2f
    fv  = a%v**p
    df  = p * fv / a%v
    d2f = (p - 1.0_wp) * df / a%v
    r   = j7_chain(a, fv, df, d2f)
  end function j7_pow

  pure type(j7) function j7_sqrt(a) result(r)
    type(j7), intent(in) :: a
    real(wp) :: s, df
    s  = sqrt(a%v)
    df = 0.5_wp / s
    r  = j7_chain(a, s, df, -0.5_wp * df / a%v)
  end function j7_sqrt

  pure type(j7) function j7_exp(a) result(r)
    type(j7), intent(in) :: a
    real(wp) :: e
    e = exp(a%v)
    r = j7_chain(a, e, e, e)
  end function j7_exp

  pure type(j7) function j7_expm1(a) result(r)
    type(j7), intent(in) :: a
    real(wp) :: e
    e = exp(a%v)
    r = j7_chain(a, sc_expm1(a%v), e, e)
  end function j7_expm1

  pure type(j7) function j7_log(a) result(r)
    type(j7), intent(in) :: a
    real(wp) :: inv1
    inv1 = 1.0_wp / a%v
    r = j7_chain(a, log(a%v), inv1, -inv1*inv1)
  end function j7_log

  pure type(j7) function j7_log1p(a) result(r)
    type(j7), intent(in) :: a
    real(wp) :: inv1
    inv1 = 1.0_wp / (1.0_wp + a%v)
    r = j7_chain(a, sc_log1p(a%v), inv1, -inv1*inv1)
  end function j7_log1p

  pure type(j7) function j7_atan(a) result(r)
    type(j7), intent(in) :: a
    real(wp) :: d
    d = 1.0_wp / (1.0_wp + a%v * a%v)
    r = j7_chain(a, atan(a%v), d, -2.0_wp * a%v * d * d)
  end function j7_atan

  ! Embed a 3-variable channel jet (rho_s, sig_ss, tau_s) into a 7-variable UKS jet
  pure type(j7) function j3_to_j7_spin(a, ispin) result(r)
    type(j3), intent(in) :: a
    integer, intent(in)  :: ispin ! 1 = alpha (1,3,6), 2 = beta (2,5,7)
    integer :: m(3), i, j, k3, k7
    if (ispin == 1) then
      m = [1, 3, 6]
    else
      m = [2, 5, 7]
    end if
    r%v = a%v
    r%g = 0.0_wp
    r%h = 0.0_wp
    do i = 1, 3
      r%g(m(i)) = a%g(i)
    end do
    k3 = 0
    do i = 1, 3
      do j = i, 3
        k3 = k3 + 1
        k7 = (m(i) - 1)*7 - (m(i)*(m(i) - 1))/2 + m(j)
        r%h(k7) = a%h(k3)
      end do
    end do
  end function j3_to_j7_spin

  !=============================================================================
  ! Section 5: Exact r2SCAN f(alpha) Polynomial Coefficient Builder
  !=============================================================================
  !-----------------------------------------------------------------------------
  ! r2scan_poly_coeffs: Computes the 8 exact coefficients ff(0:7) of the C2-smooth
  !   7th-degree switching polynomial f(alpha) on [0, 2.5] in r2SCAN exchange and
  !   correlation (Furness et al., JPCL 11, 8208 & Erratum 9248 (2020)).
  !-----------------------------------------------------------------------------
  pure subroutine r2scan_poly_coeffs(c1, c2, d, ff)
    real(wp), intent(in)  :: c1, c2, d
    real(wp), intent(out) :: ff(0:7) ! ff(k) = coeff of alpha^k
    real(wp) :: E
    E = -d * exp(-2.0_wp * c2 / 3.0_wp)
    ff(0) = 1.0_wp
    ff(1) = -c1
    ff(2) = 0.5_wp*c1*c1 - c1
    ff(3) = E*(64.0_wp*c2**3/6561.0_wp - 32.0_wp*c2**2/135.0_wp + &
               608.0_wp*c2/405.0_wp - 4528.0_wp/2025.0_wp) &
            - 1.3_wp*c1*c1 + 6.8_wp*c1 - 5.48_wp
    ff(4) = E*(-704.0_wp*c2**3/32805.0_wp + 3104.0_wp*c2**2/6075.0_wp - &
               6368.0_wp*c2/2025.0_wp + 45296.0_wp/10125.0_wp) &
            + 32.0_wp*c1*c1/25.0_wp - 8.0_wp*c1 + 984.0_wp/125.0_wp
    ff(5) = E*(896.0_wp*c2**3/54675.0_wp - 256.0_wp*c2**2/675.0_wp + &
               37888.0_wp*c2/16875.0_wp - 253696.0_wp/84375.0_wp) &
            - 76.0_wp*c1*c1/125.0_wp + 512.0_wp*c1/125.0_wp - 13752.0_wp/3125.0_wp
    ff(6) = E*(-4352.0_wp*c2**3/820125.0_wp + 6016.0_wp*c2**2/50625.0_wp - &
               171008.0_wp*c2/253125.0_wp + 217472.0_wp/253125.0_wp) &
            + 88.0_wp*c1*c1/625.0_wp - 3088.0_wp*c1/3125.0_wp + 3488.0_wp/3125.0_wp
    ff(7) = E*(512.0_wp*c2**3/820125.0_wp - 2048.0_wp*c2**2/151875.0_wp + &
               18688.0_wp*c2/253125.0_wp - 22784.0_wp/253125.0_wp) &
            - 8.0_wp*c1*c1/625.0_wp + 288.0_wp*c1/3125.0_wp - 336.0_wp/3125.0_wp
  end subroutine r2scan_poly_coeffs

  !=============================================================================
  ! Section 6: Helper Polynomials (B97, B97M-V, GVT4, mgga_series_w, r2SCAN f_alpha)
  !=============================================================================
  ! Shift polynomial sum_{k=0}^{n-1} a(k+1)*w^k into sum_{k=0}^{n-1} b(k+1)*v^k
  ! where v = 1 + w (so w = v - 1), exact via synthetic division (Horner shift)
  !-----------------------------------------------------------------------------
  ! shift_poly_w_to_v: Converts polynomial sum_{k=0}^{n-1} a(k+1)*w^k into
  !   sum_{k=0}^{n-1} b(k+1)*v^k with v = 1 + w (exact synthetic Horner shift)
  !   for cancellation-free evaluation near w = -1 (v -> 0).
  !-----------------------------------------------------------------------------
  pure subroutine shift_poly_w_to_v(n, a, b)
    integer, intent(in)   :: n
    real(wp), intent(in)  :: a(n)
    real(wp), intent(out) :: b(n)
    integer :: i, j
    b = a
    do i = 1, n - 1
      do j = n - 1, i, -1
        b(j) = b(j) - b(j + 1)
      end do
    end do
  end subroutine shift_poly_w_to_v

  !--- 2nd-order j3 AD polynomial helpers (B97, GVT4, Minnesota w-series, B97M-V, r2SCAN; ideriv=2) ---
  pure type(j3) function j3_b97_u(gam, x2) result(u)
    real(wp), intent(in) :: gam
    type(j3), intent(in) :: x2
    type(j3) :: gx
    gx = gam * x2
    if (gx%v < 1.0_wp) then
      u = gx / (1.0_wp + gx)
    else
      u = 1.0_wp - 1.0_wp / (1.0_wp + gx)
    end if
  end function j3_b97_u

  pure type(j3) function j3_b97_g(gam, c, x2) result(g)
    real(wp), intent(in) :: gam, c(5)
    type(j3), intent(in) :: x2
    type(j3) :: u
    u = j3_b97_u(gam, x2)
    g = c(1) + u*(c(2) + u*(c(3) + u*(c(4) + u*c(5))))
  end function j3_b97_g

  pure type(j3) function j3_gvt4(al, d, x2, z) result(g)
    real(wp), intent(in) :: al, d(6)
    type(j3), intent(in) :: x2, z
    type(j3) :: invg, invg2
    invg  = 1.0_wp / (1.0_wp + al * (x2 + z))
    invg2 = invg * invg
    g = d(1)*invg + (d(2)*x2 + d(3)*z)*invg2 + (d(4)*x2*x2 + d(5)*x2*z + d(6)*z*z)*invg2*invg
  end function j3_gvt4

  pure type(j3) function j3_poly_w(n, a, t) result(res)
    integer, intent(in)  :: n
    real(wp), intent(in) :: a(n)
    type(j3), intent(in) :: t
    type(j3) :: v, w
    real(wp) :: b(12)
    integer :: i
    v = (2.0_wp * K_FACTOR_C) / (K_FACTOR_C + t)
    if (v%v < 0.2_wp) then
      call shift_poly_w_to_v(n, a, b(1:n))
      res = j3_const(b(n))
      do i = n - 1, 1, -1
        res = res * v + b(i)
      end do
    else
      w = (K_FACTOR_C - t) / (K_FACTOR_C + t)
      res = j3_const(a(n))
      do i = n - 1, 1, -1
        res = res * w + a(i)
      end do
    end if
  end function j3_poly_w

  pure type(j3) function j3_b97mv_g(gam, npar, c, npow, mpow, x2, v) result(res)
    real(wp), intent(in) :: gam
    integer, intent(in)  :: npar, npow(npar), mpow(npar)
    real(wp), intent(in) :: c(npar)
    type(j3), intent(in) :: x2, v
    type(j3) :: u, w, s, term
    real(wp) :: coef(0:6), shifted(0:6)
    integer :: i, k, nmax
    u = j3_b97_u(gam, x2)
    res = j3_const(0.0_wp)
    if (v%v < 0.2_wp) then
      do i = 1, npar
        nmax = npow(i)
        coef = 0.0_wp
        coef(nmax) = c(i)
        call shift_poly_w_to_v(nmax + 1, coef(0:nmax), shifted(0:nmax))
        s = j3_const(shifted(nmax))
        do k = nmax - 1, 0, -1
          s = s * v + shifted(k)
        end do
        if (mpow(i) == 0) then
          res = res + s
        else
          res = res + s * (u**mpow(i))
        end if
      end do
    else
      w = v - 1.0_wp
      do i = 1, npar
        term = j3_const(c(i))
        if (npow(i) > 0) term = term * (w**npow(i))
        if (mpow(i) > 0) term = term * (u**mpow(i))
        res = res + term
      end do
    end if
  end function j3_b97mv_g

  pure type(j3) function j3_r2scan_f_alpha(a, c1, c2, d, ff) result(fa)
    type(j3), intent(in) :: a
    real(wp), intent(in) :: c1, c2, d, ff(0:7)
    type(j3) :: arg
    if (a%v <= 0.0_wp) then
      fa = j3_exp((-c1 * a) / (1.0_wp - a))
    else if (a%v <= 2.5_wp) then
      fa = ff(0) + a*(ff(1) + a*(ff(2) + a*(ff(3) + a*(ff(4) + a*(ff(5) + a*(ff(6) + a*ff(7)))))))
    else
      arg = c2 / (1.0_wp - a)
      if (arg%v < -700.0_wp) then
        fa = j3_const(0.0_wp)
      else
        fa = -d * j3_exp(arg)
      end if
    end if
  end function j3_r2scan_f_alpha

  !--- 2nd-order j7 AD polynomial helpers (B97, GVT4, Minnesota w-series, B97M-V, r2SCAN; ideriv=2) ---
  pure type(j7) function j7_b97_u(gam, x2) result(u)
    real(wp), intent(in) :: gam
    type(j7), intent(in) :: x2
    type(j7) :: gx
    gx = gam * x2
    if (gx%v < 1.0_wp) then
      u = gx / (1.0_wp + gx)
    else
      u = 1.0_wp - 1.0_wp / (1.0_wp + gx)
    end if
  end function j7_b97_u

  pure type(j7) function j7_b97_g(gam, c, x2) result(g)
    real(wp), intent(in) :: gam, c(5)
    type(j7), intent(in) :: x2
    type(j7) :: u
    u = j7_b97_u(gam, x2)
    g = c(1) + u*(c(2) + u*(c(3) + u*(c(4) + u*c(5))))
  end function j7_b97_g

  pure type(j7) function j7_gvt4(al, d, x2, z) result(g)
    real(wp), intent(in) :: al, d(6)
    type(j7), intent(in) :: x2, z
    type(j7) :: invg, invg2
    invg  = 1.0_wp / (1.0_wp + al * (x2 + z))
    invg2 = invg * invg
    g = d(1)*invg + (d(2)*x2 + d(3)*z)*invg2 + (d(4)*x2*x2 + d(5)*x2*z + d(6)*z*z)*invg2*invg
  end function j7_gvt4

  pure type(j7) function j7_poly_w(n, a, t) result(res)
    integer, intent(in)  :: n
    real(wp), intent(in) :: a(n)
    type(j7), intent(in) :: t
    type(j7) :: v, w
    real(wp) :: b(12)
    integer :: i
    v = (2.0_wp * K_FACTOR_C) / (K_FACTOR_C + t)
    if (v%v < 0.2_wp) then
      call shift_poly_w_to_v(n, a, b(1:n))
      res = j7_const(b(n))
      do i = n - 1, 1, -1
        res = res * v + b(i)
      end do
    else
      w = (K_FACTOR_C - t) / (K_FACTOR_C + t)
      res = j7_const(a(n))
      do i = n - 1, 1, -1
        res = res * w + a(i)
      end do
    end if
  end function j7_poly_w

  pure type(j7) function j7_b97mv_g(gam, npar, c, npow, mpow, x2, v) result(res)
    real(wp), intent(in) :: gam
    integer, intent(in)  :: npar, npow(npar), mpow(npar)
    real(wp), intent(in) :: c(npar)
    type(j7), intent(in) :: x2, v
    type(j7) :: u, w, s, term
    real(wp) :: coef(0:6), shifted(0:6)
    integer :: i, k, nmax
    u = j7_b97_u(gam, x2)
    res = j7_const(0.0_wp)
    if (v%v < 0.2_wp) then
      do i = 1, npar
        nmax = npow(i)
        coef = 0.0_wp
        coef(nmax) = c(i)
        call shift_poly_w_to_v(nmax + 1, coef(0:nmax), shifted(0:nmax))
        s = j7_const(shifted(nmax))
        do k = nmax - 1, 0, -1
          s = s * v + shifted(k)
        end do
        if (mpow(i) == 0) then
          res = res + s
        else
          res = res + s * (u**mpow(i))
        end if
      end do
    else
      w = v - 1.0_wp
      do i = 1, npar
        term = j7_const(c(i))
        if (npow(i) > 0) term = term * (w**npow(i))
        if (mpow(i) > 0) term = term * (u**mpow(i))
        res = res + term
      end do
    end if
  end function j7_b97mv_g

  pure type(j7) function j7_r2scan_f_alpha(a, c1, c2, d, ff) result(fa)
    type(j7), intent(in) :: a
    real(wp), intent(in) :: c1, c2, d, ff(0:7)
    type(j7) :: arg
    if (a%v <= 0.0_wp) then
      fa = j7_exp((-c1 * a) / (1.0_wp - a))
    else if (a%v <= 2.5_wp) then
      fa = ff(0) + a*(ff(1) + a*(ff(2) + a*(ff(3) + a*(ff(4) + a*(ff(5) + a*(ff(6) + a*ff(7)))))))
    else
      arg = c2 / (1.0_wp - a)
      if (arg%v < -700.0_wp) then
        fa = j7_const(0.0_wp)
      else
        fa = -d * j7_exp(arg)
      end if
    end if
  end function j7_r2scan_f_alpha


  !=============================================================================
  ! Section 7: Fast Vectorized Analytical Building Blocks & Exchange Kernels
  !            (ideriv = 0 and ideriv = 1; flat loops, zero AD overhead)
  !
  ! Design:
  !   * All 15 exchange functionals are spin-additive:
  !       UKS: f_x(ra, rb, saa, sbb, ta, tb) = f_x^spin(ra,saa,ta) + f_x^spin(rb,sbb,tb)
  !       RKS: f_x(rho, sig, tau)            = 2 * f_x^spin(rho/2, sig/4, tau/2)
  !   * Every spin-channel kernel x_*_01 evaluates f_x^spin = -X_FACTOR_C * r43 * F_x
  !     inside a flat, SIMD-vectorizable `do i = 1, n` loop and ADDS its
  !     contribution into (zk, vrho, vsigma, vtau).
  !   * Universal 1st-derivative chain rule from (F_x, dFx/dr13, dFx/dx2, dFx/dt):
  !       vrho   += -X_FACTOR_C * r13 * ((4/3)*Fx + (1/3)*r13*dFx_dr13
  !                                      - (8/3)*x2*dFx_dx2 - (5/3)*t*dFx_dt)
  !       vsigma += (-X_FACTOR_C / r43) * dFx_dx2
  !       vtau   += (-X_FACTOR_C / r13) * dFx_dt
  !=============================================================================

  !-----------------------------------------------------------------------------
  ! b97_g_01: Evaluates the Becke-97 rational power series enhancement factor
  !   g(x2) = sum_{k=0}^4 c(k+1) * u^k,  where u = gam*x2 / (1 + gam*x2),
  !   and its exact 1st derivative dg/dx2.
  !-----------------------------------------------------------------------------
  pure subroutine b97_g_01(gam, c, x2, g, dg_dx2)
    real(wp), intent(in)  :: gam, c(5), x2
    real(wp), intent(out) :: g, dg_dx2
    real(wp) :: gx, inv1p, u, dg_du
    gx    = gam * x2
    inv1p = 1.0_wp / (1.0_wp + gx)
    if (gx < 1.0_wp) then
      u = gx * inv1p
    else
      u = 1.0_wp - inv1p
    end if
    g      = c(1) + u*(c(2) + u*(c(3) + u*(c(4) + u*c(5))))
    dg_du  = c(2) + u*(2.0_wp*c(3) + u*(3.0_wp*c(4) + u*4.0_wp*c(5)))
    dg_dx2 = dg_du * gam * inv1p * inv1p
  end subroutine b97_g_01

  !-----------------------------------------------------------------------------
  ! gvt4_01: Evaluates the M06-family Van Voorhis-Scuseria (GVT4) rational term
  !   g(x2, z) = d1/D + (d2*x2 + d3*z)/D^2 + (d4*x2^2 + d5*x2*z + d6*z^2)/D^3,
  !   with D = 1 + al*(x2 + z), and its partial derivatives dg/dx2 and dg/dz.
  !-----------------------------------------------------------------------------
  pure subroutine gvt4_01(al, d, x2, z, g, dg_dx2, dg_dz)
    real(wp), intent(in)  :: al, d(6), x2, z
    real(wp), intent(out) :: g, dg_dx2, dg_dz
    real(wp) :: invg, invg2, invg3, p1, p2, dcom
    invg   = 1.0_wp / (1.0_wp + al * (x2 + z))
    invg2  = invg * invg
    invg3  = invg2 * invg
    p1     = d(2)*x2 + d(3)*z
    p2     = d(4)*x2*x2 + d(5)*x2*z + d(6)*z*z
    g      = d(1)*invg + p1*invg2 + p2*invg3
    dcom   = -al * (d(1)*invg2 + 2.0_wp*p1*invg3 + 3.0_wp*p2*invg2*invg2)
    dg_dx2 = dcom + d(2)*invg2 + (2.0_wp*d(4)*x2 + d(5)*z)*invg3
    dg_dz  = dcom + d(3)*invg2 + (d(5)*x2 + 2.0_wp*d(6)*z)*invg3
  end subroutine gvt4_01

  !-----------------------------------------------------------------------------
  ! poly_w_01: Evaluates Minnesota kinetic-energy polynomial
  !   P(t) = sum_{k=0}^{n-1} a(k+1) * w^k,  w = (K_FACTOR_C - t)/(K_FACTOR_C + t),
  !   and dP/dt. Uses pre-shifted coefficients b(1:n) in v = 1+w when v < 0.2
  !   to avoid catastrophic cancellation as t -> infinity (w -> -1).
  !-----------------------------------------------------------------------------
  pure subroutine poly_w_01(n, a, b, t, val, dval_dt)
    integer,  intent(in)  :: n
    real(wp), intent(in)  :: a(n), b(n), t
    real(wp), intent(out) :: val, dval_dt
    real(wp) :: invkt, v, w, dv
    integer  :: k
    invkt = 1.0_wp / (K_FACTOR_C + t)
    v     = 2.0_wp * K_FACTOR_C * invkt
    if (v < 0.2_wp) then
      val = b(n); dv = 0.0_wp
      do k = n - 1, 1, -1
        dv  = dv * v + val
        val = val * v + b(k)
      end do
    else
      w   = (K_FACTOR_C - t) * invkt
      val = a(n); dv = 0.0_wp
      do k = n - 1, 1, -1
        dv  = dv * w + val
        val = val * w + a(k)
      end do
    end if
    dval_dt = -dv * v * invkt
  end subroutine poly_w_01

  !-----------------------------------------------------------------------------
  ! b97mv_g_01: Evaluates the B97M-rV / wB97M-V bivariate enhancement factor
  !   g(x2, v) = sum_{j=1}^{npar} c(j) * (v - 1)^npow(j) * u(x2)^mpow(j),
  !   with u = gam*x2/(1 + gam*x2), and exact partial derivatives dg/dx2, dg/dv.
  !   Uses shifted Horner evaluation in v when v < 0.2 to preserve precision.
  !-----------------------------------------------------------------------------
  pure subroutine b97mv_g_01(gam, npar, c, npow, mpow, x2, v, val, dg_dx2, dg_dv)
    real(wp), intent(in)  :: gam, x2, v
    integer,  intent(in)  :: npar, npow(npar), mpow(npar)
    real(wp), intent(in)  :: c(npar)
    real(wp), intent(out) :: val, dg_dx2, dg_dv
    real(wp) :: gx, inv1p, u, du_dx2, w, sw, dsw, su, dsu, dg_du
    real(wp) :: coef(0:6), shifted(0:6)
    integer  :: j, k, n, m
    gx     = gam * x2
    inv1p  = 1.0_wp / (1.0_wp + gx)
    if (gx < 1.0_wp) then
      u = gx * inv1p
    else
      u = 1.0_wp - inv1p
    end if
    du_dx2 = gam * inv1p * inv1p
    val    = 0.0_wp
    dg_du  = 0.0_wp
    dg_dv  = 0.0_wp
    if (v < 0.2_wp) then
      do j = 1, npar
        n = npow(j); m = mpow(j)
        if (n == 0) then
          sw = c(j); dsw = 0.0_wp
        else
          coef(0:n) = 0.0_wp
          coef(n)   = c(j)
          call shift_poly_w_to_v(n + 1, coef(0:n), shifted(0:n))
          sw = shifted(n); dsw = 0.0_wp
          do k = n - 1, 0, -1
            dsw = dsw * v + sw
            sw  = sw  * v + shifted(k)
          end do
        end if
        if (m == 0) then
          su = 1.0_wp; dsu = 0.0_wp
        else if (m == 1) then
          su = u; dsu = 1.0_wp
        else
          dsu = real(m, wp) * (u**(m - 1))
          su  = (u**(m - 1)) * u
        end if
        val   = val   + sw  * su
        dg_dv = dg_dv + dsw * su
        dg_du = dg_du + sw  * dsu
      end do
    else
      w = v - 1.0_wp
      do j = 1, npar
        n = npow(j); m = mpow(j)
        if (n == 0) then
          sw = c(j); dsw = 0.0_wp
        else if (n == 1) then
          sw = c(j) * w; dsw = c(j)
        else
          dsw = c(j) * real(n, wp) * (w**(n - 1))
          sw  = c(j) * (w**(n - 1)) * w
        end if
        if (m == 0) then
          su = 1.0_wp; dsu = 0.0_wp
        else if (m == 1) then
          su = u; dsu = 1.0_wp
        else
          dsu = real(m, wp) * (u**(m - 1))
          su  = (u**(m - 1)) * u
        end if
        val   = val   + sw  * su
        dg_dv = dg_dv + dsw * su
        dg_du = dg_du + sw  * dsu
      end do
    end if
    dg_dx2 = dg_du * du_dx2
  end subroutine b97mv_g_01

  !-----------------------------------------------------------------------------
  ! r2scan_f_alpha_01: Evaluates the r2SCAN smooth switching function f(alpha)
  !   (piecewise exponential for alpha <= 0 and alpha > 2.5, 7th-degree C2
  !   polynomial ff(0:7) on [0, 2.5]) and its 1st derivative df/dalpha.
  !-----------------------------------------------------------------------------
  pure subroutine r2scan_f_alpha_01(a, c1, c2, d, ff, fa, dfa_da)
    real(wp), intent(in)  :: a, c1, c2, d, ff(0:7)
    real(wp), intent(out) :: fa, dfa_da
    real(wp) :: oma, arg
    integer  :: k
    if (a <= 0.0_wp) then
      oma    = 1.0_wp - a
      fa     = exp(-c1 * a / oma)
      dfa_da = fa * (-c1 / (oma * oma))
    else if (a <= 2.5_wp) then
      fa = ff(7); dfa_da = 0.0_wp
      do k = 6, 0, -1
        dfa_da = dfa_da * a + fa
        fa     = fa     * a + ff(k)
      end do
    else
      oma = 1.0_wp - a
      arg = c2 / oma
      if (arg < -700.0_wp) then
        fa     = 0.0_wp
        dfa_da = 0.0_wp
      else
        fa     = -d * exp(arg)
        dfa_da = fa * (c2 / (oma * oma))
      end if
    end if
  end subroutine r2scan_f_alpha_01

  !-----------------------------------------------------------------------------
  ! x_lda_01: Vectorized single-spin Slater/Dirac LDA exchange (ideriv = 0, 1).
  !   f_x^spin(rho) = -X_FACTOR_C * rho^(4/3). Adds into (zk, vr).
  !-----------------------------------------------------------------------------
  pure subroutine x_lda_01(ideriv, n, rho, zk, vr)
    integer,  intent(in)    :: ideriv, n
    real(wp), intent(in)    :: rho(n)
    real(wp), intent(inout) :: zk(n), vr(n)
    real(wp) :: r, r13
    integer  :: i
    if (ideriv == 0) then
      do i = 1, n
        r = rho(i)
        if (r > DENS_TOL) then
          zk(i) = zk(i) - X_FACTOR_C * (r**(1.0_wp/3.0_wp)) * r
        end if
      end do
    else
      do i = 1, n
        r = rho(i)
        if (r > DENS_TOL) then
          r13   = r**(1.0_wp/3.0_wp)
          zk(i) = zk(i) - X_FACTOR_C * r13 * r
          vr(i) = vr(i) - (4.0_wp/3.0_wp) * X_FACTOR_C * r13
        end if
      end do
    end if
  end subroutine x_lda_01

  !-----------------------------------------------------------------------------
  ! x_b88_01: Vectorized single-spin Becke 1988 (B88) GGA exchange (ideriv=0,1).
  !   Ref: A. D. Becke, Phys. Rev. A 38, 3098 (1988), beta = 0.0042.
  !   Adds into (zk, vr, vs).
  !-----------------------------------------------------------------------------
  pure subroutine x_b88_01(ideriv, n, rho, sig, zk, vr, vs)
    integer,  intent(in)    :: ideriv, n
    real(wp), intent(in)    :: rho(n), sig(n)
    real(wp), intent(inout) :: zk(n), vr(n), vs(n)
    real(wp), parameter :: BETA_B88 = 0.0042_wp
    real(wp), parameter :: C_B88    = BETA_B88 / X_FACTOR_C
    real(wp), parameter :: SIX_B88  = 6.0_wp * BETA_B88
    real(wp) :: r, r13, r43, x2, ash, dash, d2, den, fx, dfx
    integer  :: i
    if (ideriv == 0) then
      do i = 1, n
        r = rho(i)
        if (r > DENS_TOL) then
          r13 = r**(1.0_wp/3.0_wp)
          r43 = r13 * r
          x2  = sig(i) / (r43 * r43)
          call eval_x_asinh_cx(1.0_wp, x2, ash, dash, d2)
          fx    = 1.0_wp + C_B88 * x2 / (1.0_wp + SIX_B88 * ash)
          zk(i) = zk(i) - X_FACTOR_C * r43 * fx
        end if
      end do
    else
      do i = 1, n
        r = rho(i)
        if (r > DENS_TOL) then
          r13 = r**(1.0_wp/3.0_wp)
          r43 = r13 * r
          x2  = sig(i) / (r43 * r43)
          call eval_x_asinh_cx(1.0_wp, x2, ash, dash, d2)
          den   = 1.0_wp + SIX_B88 * ash
          fx    = 1.0_wp + C_B88 * x2 / den
          dfx   = C_B88 * (den - SIX_B88 * x2 * dash) / (den * den)
          zk(i) = zk(i) - X_FACTOR_C * r43 * fx
          vr(i) = vr(i) - X_FACTOR_C * r13 * ((4.0_wp/3.0_wp)*fx - (8.0_wp/3.0_wp)*x2*dfx)
          vs(i) = vs(i) - (X_FACTOR_C / r43) * dfx
        end if
      end do
    end if
  end subroutine x_b88_01

  !-----------------------------------------------------------------------------
  ! x_pbe_01: Vectorized single-spin PBE GGA exchange (ideriv = 0, 1).
  !   Ref: Perdew, Burke, Ernzerhof, PRL 77, 3865 (1996).
  !   Adds into (zk, vr, vs).
  !-----------------------------------------------------------------------------
  pure subroutine x_pbe_01(ideriv, n, rho, sig, zk, vr, vs)
    integer,  intent(in)    :: ideriv, n
    real(wp), intent(in)    :: rho(n), sig(n)
    real(wp), intent(inout) :: zk(n), vr(n), vs(n)
    real(wp) :: r, r13, r43, x2, p, den, fx, dfx, ratio
    integer  :: i
    if (ideriv == 0) then
      do i = 1, n
        r = rho(i)
        if (r > DENS_TOL) then
          r13   = r**(1.0_wp/3.0_wp)
          r43   = r13 * r
          p     = X2S2 * sig(i) / (r43 * r43)
          fx    = 1.0_wp + (KAPPA_PBE * MU_PBE * p) / (KAPPA_PBE + MU_PBE * p)
          zk(i) = zk(i) - X_FACTOR_C * r43 * fx
        end if
      end do
    else
      do i = 1, n
        r = rho(i)
        if (r > DENS_TOL) then
          r13   = r**(1.0_wp/3.0_wp)
          r43   = r13 * r
          x2    = sig(i) / (r43 * r43)
          p     = X2S2 * x2
          den   = KAPPA_PBE + MU_PBE * p
          ratio = KAPPA_PBE / den
          fx    = 1.0_wp + MU_PBE * p * ratio
          dfx   = X2S2 * MU_PBE * ratio * ratio
          zk(i) = zk(i) - X_FACTOR_C * r43 * fx
          vr(i) = vr(i) - X_FACTOR_C * r13 * ((4.0_wp/3.0_wp)*fx - (8.0_wp/3.0_wp)*x2*dfx)
          vs(i) = vs(i) - (X_FACTOR_C / r43) * dfx
        end if
      end do
    end if
  end subroutine x_pbe_01

  !-----------------------------------------------------------------------------
  ! x_pw91_01: Vectorized single-spin PW91 GGA exchange (ideriv = 0, 1).
  !   Ref: Perdew et al., Phys. Rev. B 46, 6671 (1992).
  !   Adds into (zk, vr, vs).
  !-----------------------------------------------------------------------------
  pure subroutine x_pw91_01(ideriv, n, rho, sig, zk, vr, vs)
    integer,  intent(in)    :: ideriv, n
    real(wp), intent(in)    :: rho(n), sig(n)
    real(wp), intent(inout) :: zk(n), vr(n), vs(n)
    real(wp) :: r, r13, r43, x2, s2, ash, dash, d2, e100, num, den, dnum, dden, fx, dfx
    integer  :: i
    if (ideriv == 0) then
      do i = 1, n
        r = rho(i)
        if (r > DENS_TOL) then
          r13 = r**(1.0_wp/3.0_wp)
          r43 = r13 * r
          s2  = X2S2 * sig(i) / (r43 * r43)
          call eval_x_asinh_cx(7.7956_wp, s2, ash, dash, d2)
          num   = 1.0_wp + 0.19645_wp*ash + (0.2743_wp - 0.1508_wp*exp(-100.0_wp*s2))*s2
          den   = 1.0_wp + 0.19645_wp*ash + 0.004_wp*s2*s2
          zk(i) = zk(i) - X_FACTOR_C * r43 * (num / den)
        end if
      end do
    else
      do i = 1, n
        r = rho(i)
        if (r > DENS_TOL) then
          r13 = r**(1.0_wp/3.0_wp)
          r43 = r13 * r
          x2  = sig(i) / (r43 * r43)
          s2  = X2S2 * x2
          call eval_x_asinh_cx(7.7956_wp, s2, ash, dash, d2)
          e100  = exp(-100.0_wp * s2)
          num   = 1.0_wp + 0.19645_wp*ash + (0.2743_wp - 0.1508_wp*e100)*s2
          den   = 1.0_wp + 0.19645_wp*ash + 0.004_wp*s2*s2
          dnum  = 0.19645_wp*dash + 0.2743_wp - 0.1508_wp*e100*(1.0_wp - 100.0_wp*s2)
          dden  = 0.19645_wp*dash + 0.008_wp*s2
          fx    = num / den
          dfx   = X2S2 * (dnum*den - num*dden) / (den * den)
          zk(i) = zk(i) - X_FACTOR_C * r43 * fx
          vr(i) = vr(i) - X_FACTOR_C * r13 * ((4.0_wp/3.0_wp)*fx - (8.0_wp/3.0_wp)*x2*dfx)
          vs(i) = vs(i) - (X_FACTOR_C / r43) * dfx
        end if
      end do
    end if
  end subroutine x_pw91_01

  !-----------------------------------------------------------------------------
  ! x_b97_01: Vectorized single-spin B97-type GGA exchange (ideriv = 0, 1).
  !   Shared by B97 (Becke 1997) and HCTH/407 (Boese & Handy 2001) via
  !   parameter array cx(5) and gamma = 0.004. Adds into (zk, vr, vs).
  !-----------------------------------------------------------------------------
  pure subroutine x_b97_01(ideriv, n, cx, rho, sig, zk, vr, vs)
    integer,  intent(in)    :: ideriv, n
    real(wp), intent(in)    :: cx(5), rho(n), sig(n)
    real(wp), intent(inout) :: zk(n), vr(n), vs(n)
    real(wp) :: r, r13, r43, x2, fx, dfx
    integer  :: i
    if (ideriv == 0) then
      do i = 1, n
        r = rho(i)
        if (r > DENS_TOL) then
          r13 = r**(1.0_wp/3.0_wp)
          r43 = r13 * r
          x2  = sig(i) / (r43 * r43)
          call b97_g_01(0.004_wp, cx, x2, fx, dfx)
          zk(i) = zk(i) - X_FACTOR_C * r43 * fx
        end if
      end do
    else
      do i = 1, n
        r = rho(i)
        if (r > DENS_TOL) then
          r13 = r**(1.0_wp/3.0_wp)
          r43 = r13 * r
          x2  = sig(i) / (r43 * r43)
          call b97_g_01(0.004_wp, cx, x2, fx, dfx)
          zk(i) = zk(i) - X_FACTOR_C * r43 * fx
          vr(i) = vr(i) - X_FACTOR_C * r13 * ((4.0_wp/3.0_wp)*fx - (8.0_wp/3.0_wp)*x2*dfx)
          vs(i) = vs(i) - (X_FACTOR_C / r43) * dfx
        end if
      end do
    end if
  end subroutine x_b97_01

  !-----------------------------------------------------------------------------
  ! x_wb97xd_01: Vectorized single-spin wB97X-D short-range GGA exchange
  !   (omega = 0.2; excluding HF exchange and D2 dispersion; ideriv = 0, 1).
  !   Ref: Chai & Head-Gordon, PCCP 10, 6615 (2008). Adds into (zk, vr, vs).
  !-----------------------------------------------------------------------------
  pure subroutine x_wb97xd_01(ideriv, n, rho, sig, zk, vr, vs)
    integer,  intent(in)    :: ideriv, n
    real(wp), intent(in)    :: rho(n), sig(n)
    real(wp), intent(inout) :: zk(n), vr(n), vs(n)
    real(wp), parameter :: ATT_C = WB97XD_OMEGA / (2.0_wp * (6.0_wp * PI * PI)**(1.0_wp/3.0_wp))
    real(wp) :: r, r13, r43, x2, att_a, att_f, datt, d2, g, dg, fx, dfx_dr13, dfx_dx2
    integer  :: i
    if (ideriv == 0) then
      do i = 1, n
        r = rho(i)
        if (r > DENS_TOL) then
          r13   = r**(1.0_wp/3.0_wp)
          r43   = r13 * r
          x2    = sig(i) / (r43 * r43)
          att_a = ATT_C / r13
          call eval_attenuation_erf(att_a, att_f, datt, d2)
          call b97_g_01(0.004_wp, WB97XD_CX, x2, g, dg)
          zk(i) = zk(i) - X_FACTOR_C * r43 * att_f * g
        end if
      end do
    else
      do i = 1, n
        r = rho(i)
        if (r > DENS_TOL) then
          r13   = r**(1.0_wp/3.0_wp)
          r43   = r13 * r
          x2    = sig(i) / (r43 * r43)
          att_a = ATT_C / r13
          call eval_attenuation_erf(att_a, att_f, datt, d2)
          call b97_g_01(0.004_wp, WB97XD_CX, x2, g, dg)
          fx       = att_f * g
          dfx_dr13 = -datt * (att_a / r13) * g
          dfx_dx2  = att_f * dg
          zk(i)    = zk(i) - X_FACTOR_C * r43 * fx
          vr(i)    = vr(i) - X_FACTOR_C * r13 * ((4.0_wp/3.0_wp)*fx + (1.0_wp/3.0_wp)*r13*dfx_dr13 &
                                                 - (8.0_wp/3.0_wp)*x2*dfx_dx2)
          vs(i)    = vs(i) - (X_FACTOR_C / r43) * dfx_dx2
        end if
      end do
    end if
  end subroutine x_wb97xd_01

  !-----------------------------------------------------------------------------
  ! x_tpss_01: Vectorized single-spin TPSS (irev=0) and revTPSS (irev=1)
  !   meta-GGA exchange (ideriv = 0, 1).
  !   Refs: Tao et al., PRL 91, 146401 (2003); Perdew et al., PRL 103, 026403
  !   (2009) & Erratum PRL 106, 179902 (2011). Adds into (zk, vr, vs, vt).
  !-----------------------------------------------------------------------------
  pure subroutine x_tpss_01(ideriv, irev, n, rho, sig, tau, zk, vr, vs, vt)
    integer,  intent(in)    :: ideriv, irev, n
    real(wp), intent(in)    :: rho(n), sig(n), tau(n)
    real(wp), intent(inout) :: zk(n), vr(n), vs(n), vt(n)
    real(wp), parameter :: C_ZPR = 9.0_wp / (1600.0_wp * X2S2 * X2S2)
    real(wp) :: b_p, c_p, e_p, sqe, kap_p, mu_p
    real(wp) :: r, r13, r43, r53, x2, p, t, z, alpha, u, du, qb_sat, dqb_da, qb
    real(wp) :: rt, zproot, z2, z1p, zpow, dzpow, czterm, dcz_dz, num, den, fx_t, fx
    real(wp) :: dnum_dp, dnum_dz, dnum_dqb, dnum_dzpr, dden_dp, dfxt_dp, dfxt_dz, dfxt_dqb, dfxt_dzpr
    real(wp) :: dfx_dfxt, dfx_dx2, dfx_dt, dz_dx2, dz_dt, da_dx2, da_dt, dqb_dx2, dqb_dt, dzpr_dx2, dzpr_dt
    integer  :: i, if_exp

    if (irev == 0) then
      b_p = TPSS_X_B; c_p = TPSS_X_C; e_p = TPSS_X_E
      kap_p = TPSS_X_KAPPA; mu_p = TPSS_X_MU; if_exp = 2
    else
      b_p = REVTPSS_X_B; c_p = REVTPSS_X_C; e_p = REVTPSS_X_E
      kap_p = REVTPSS_X_KAPPA; mu_p = REVTPSS_X_MU; if_exp = 3
    end if
    sqe = sqrt(e_p)

    if (ideriv == 0) then
      do i = 1, n
        r = rho(i)
        if (r > MGGA_TOL) then
          r13   = r**(1.0_wp/3.0_wp)
          r43   = r13 * r
          r53   = r43 * r13
          x2    = sig(i) / (r43 * r43)
          p     = X2S2 * x2
          t     = max(tau(i), TAU_FLOOR) / r53
          z     = x2 / (8.0_wp * t)
          alpha = (t - 0.125_wp * x2) / K_FACTOR_C
          if (alpha <= 1.0_wp) then
            qb_sat = (alpha - 1.0_wp) / sqrt(1.0_wp + b_p * alpha * (alpha - 1.0_wp))
          else
            u      = 1.0_wp / alpha
            qb_sat = (1.0_wp - u) / sqrt(u*u + b_p * (1.0_wp - u))
          end if
          qb     = 0.45_wp * qb_sat + (2.0_wp/3.0_wp) * p
          zproot = p * sqrt(0.5_wp * (C_ZPR / (t * t) + 1.0_wp))
          z2     = z * z
          z1p    = 1.0_wp + z2
          zpow   = z**if_exp
          num    = (MU_GE + c_p * zpow / (z1p * z1p)) * p &
                 + (146.0_wp/2025.0_wp) * qb * qb &
                 - (73.0_wp/405.0_wp) * qb * zproot &
                 + (MU_GE * MU_GE / kap_p) * p * p &
                 + (2.0_wp * sqe * MU_GE * 0.36_wp) * z2 &
                 + (e_p * mu_p) * (p * p * p)
          den    = (1.0_wp + sqe * p)**2
          fx_t   = num / den
          fx     = 1.0_wp + kap_p * fx_t / (kap_p + fx_t)
          zk(i)  = zk(i) - X_FACTOR_C * r43 * fx
        end if
      end do
    else
      do i = 1, n
        r = rho(i)
        if (r > MGGA_TOL) then
          r13   = r**(1.0_wp/3.0_wp)
          r43   = r13 * r
          r53   = r43 * r13
          x2    = sig(i) / (r43 * r43)
          p     = X2S2 * x2
          t     = max(tau(i), TAU_FLOOR) / r53
          z     = x2 / (8.0_wp * t)
          alpha = (t - 0.125_wp * x2) / K_FACTOR_C
          if (alpha <= 1.0_wp) then
            du     = 1.0_wp + b_p * alpha * (alpha - 1.0_wp)
            qb_sat = (alpha - 1.0_wp) / sqrt(du)
            dqb_da = (1.0_wp + 0.5_wp * b_p * (alpha - 1.0_wp)) / (du * sqrt(du))
          else
            u      = 1.0_wp / alpha
            du     = u * u + b_p * (1.0_wp - u)
            qb_sat = (1.0_wp - u) / sqrt(du)
            dqb_da = (u*u*u + 0.5_wp * b_p * u * u * (1.0_wp - u)) / (du * sqrt(du))
          end if
          qb     = 0.45_wp * qb_sat + (2.0_wp/3.0_wp) * p
          rt     = sqrt(0.5_wp * (C_ZPR / (t * t) + 1.0_wp))
          zproot = p * rt
          z2     = z * z
          z1p    = 1.0_wp + z2
          if (if_exp == 2) then
            zpow  = z2
            dzpow = 2.0_wp * z
          else
            zpow  = z2 * z
            dzpow = 3.0_wp * z2
          end if
          czterm = c_p * zpow / (z1p * z1p)
          dcz_dz = c_p * (dzpow * z1p - 4.0_wp * z * zpow) / (z1p * z1p * z1p)
          num    = (MU_GE + czterm) * p &
                 + (146.0_wp/2025.0_wp) * qb * qb &
                 - (73.0_wp/405.0_wp) * qb * zproot &
                 + (MU_GE * MU_GE / kap_p) * p * p &
                 + (2.0_wp * sqe * MU_GE * 0.36_wp) * z2 &
                 + (e_p * mu_p) * (p * p * p)
          den    = (1.0_wp + sqe * p)**2
          fx_t   = num / den
          fx     = 1.0_wp + kap_p * fx_t / (kap_p + fx_t)

          dnum_dp   = (MU_GE + czterm) + 2.0_wp*(MU_GE * MU_GE / kap_p)*p + 3.0_wp*(e_p * mu_p)*p*p
          dnum_dz   = dcz_dz * p + (4.0_wp * sqe * MU_GE * 0.36_wp) * z
          dnum_dqb  = (292.0_wp/2025.0_wp) * qb - (73.0_wp/405.0_wp) * zproot
          dnum_dzpr = -(73.0_wp/405.0_wp) * qb
          dden_dp   = 2.0_wp * sqe * (1.0_wp + sqe * p)

          dfxt_dp   = (dnum_dp - fx_t * dden_dp) / den
          dfxt_dz   = dnum_dz / den
          dfxt_dqb  = dnum_dqb / den
          dfxt_dzpr = dnum_dzpr / den

          dz_dx2   = 1.0_wp / (8.0_wp * t)
          dz_dt    = -z / t
          da_dx2   = -0.125_wp / K_FACTOR_C
          da_dt    =  1.0_wp / K_FACTOR_C
          dqb_dx2  = 0.45_wp * dqb_da * da_dx2 + (2.0_wp/3.0_wp) * X2S2
          dqb_dt   = 0.45_wp * dqb_da * da_dt
          dzpr_dx2 = X2S2 * rt
          dzpr_dt  = p * (-0.5_wp * C_ZPR / (t * t * t)) / rt

          dfx_dfxt = (kap_p / (kap_p + fx_t))**2
          dfx_dx2  = dfx_dfxt * (dfxt_dp*X2S2 + dfxt_dz*dz_dx2 + dfxt_dqb*dqb_dx2 + dfxt_dzpr*dzpr_dx2)
          dfx_dt   = dfx_dfxt * (dfxt_dz*dz_dt + dfxt_dqb*dqb_dt + dfxt_dzpr*dzpr_dt)

          zk(i) = zk(i) - X_FACTOR_C * r43 * fx
          vr(i) = vr(i) - X_FACTOR_C * r13 * ((4.0_wp/3.0_wp)*fx - (8.0_wp/3.0_wp)*x2*dfx_dx2 - (5.0_wp/3.0_wp)*t*dfx_dt)
          vs(i) = vs(i) - (X_FACTOR_C / r43) * dfx_dx2
          vt(i) = vt(i) - (X_FACTOR_C / r13) * dfx_dt
        end if
      end do
    end if
  end subroutine x_tpss_01

  !-----------------------------------------------------------------------------
  ! x_r2scan_01: Vectorized single-spin r2SCAN meta-GGA exchange (ideriv = 0,1).
  !   Ref: Furness et al., JPCL 11, 8208 (2020) & Erratum JPCL 11, 9248 (2020).
  !   Adds into (zk, vr, vs, vt).
  !-----------------------------------------------------------------------------
  pure subroutine x_r2scan_01(ideriv, n, rho, sig, tau, zk, vr, vs, vt)
    integer,  intent(in)    :: ideriv, n
    real(wp), intent(in)    :: rho(n), sig(n), tau(n)
    real(wp), intent(inout) :: zk(n), vr(n), vs(n), vt(n)
    real(wp), parameter :: CN_R2   = 20.0_wp/27.0_wp + (5.0_wp/3.0_wp)*R2SCAN_ETA
    real(wp), parameter :: INV_DP4 = 1.0_wp / (R2SCAN_DP2**4)
    real(wp) :: ff(0:7), c2_r2, r, r13, r43, r53, x2, p, t, den_a, alpha
    real(wp) :: edp, xr2, dxr2_dp, h1x, dh1x_dp, fa, dfa_da, gx, dgx_dp, d2
    real(wp) :: hmix, fx, dfx_dp, dfx_da, da_dx2, da_dt, dfx_dx2, dfx_dt
    integer  :: i, k

    call r2scan_poly_coeffs(R2SCAN_C1X, R2SCAN_C2X, R2SCAN_DX, ff)
    c2_r2 = 0.0_wp
    do k = 1, 7
      c2_r2 = c2_r2 + real(k, wp) * ff(k)
    end do
    c2_r2 = -c2_r2 * (1.0_wp - SCAN_H0X) * CN_R2

    if (ideriv == 0) then
      do i = 1, n
        r = rho(i)
        if (r > MGGA_TOL) then
          r13   = r**(1.0_wp/3.0_wp)
          r43   = r13 * r
          r53   = r43 * r13
          x2    = sig(i) / (r43 * r43)
          p     = X2S2 * x2
          t     = tau(i) / r53
          alpha = (t - 0.125_wp * x2) / (K_FACTOR_C + (R2SCAN_ETA * 0.125_wp) * x2)
          xr2   = (c2_r2 * exp(-(p * p) * INV_DP4) + MU_GE) * p
          h1x   = 1.0_wp + R2SCAN_K1 * xr2 / (R2SCAN_K1 + xr2)
          call r2scan_f_alpha_01(alpha, R2SCAN_C1X, R2SCAN_C2X, R2SCAN_DX, ff, fa, dfa_da)
          call eval_scan_gx(p, gx, dgx_dp, d2)
          fx    = (h1x + fa * (SCAN_H0X - h1x)) * gx
          zk(i) = zk(i) - X_FACTOR_C * r43 * fx
        end if
      end do
    else
      do i = 1, n
        r = rho(i)
        if (r > MGGA_TOL) then
          r13     = r**(1.0_wp/3.0_wp)
          r43     = r13 * r
          r53     = r43 * r13
          x2      = sig(i) / (r43 * r43)
          p       = X2S2 * x2
          t       = tau(i) / r53
          den_a   = K_FACTOR_C + (R2SCAN_ETA * 0.125_wp) * x2
          alpha   = (t - 0.125_wp * x2) / den_a
          edp     = exp(-(p * p) * INV_DP4)
          xr2     = (c2_r2 * edp + MU_GE) * p
          dxr2_dp = c2_r2 * edp * (1.0_wp - 2.0_wp * p * p * INV_DP4) + MU_GE
          h1x     = 1.0_wp + R2SCAN_K1 * xr2 / (R2SCAN_K1 + xr2)
          dh1x_dp = (R2SCAN_K1 / (R2SCAN_K1 + xr2))**2 * dxr2_dp
          call r2scan_f_alpha_01(alpha, R2SCAN_C1X, R2SCAN_C2X, R2SCAN_DX, ff, fa, dfa_da)
          call eval_scan_gx(p, gx, dgx_dp, d2)
          hmix    = h1x + fa * (SCAN_H0X - h1x)
          fx      = hmix * gx
          dfx_dp  = dh1x_dp * (1.0_wp - fa) * gx + hmix * dgx_dp
          dfx_da  = dfa_da * (SCAN_H0X - h1x) * gx
          da_dx2  = (-0.125_wp - alpha * (R2SCAN_ETA * 0.125_wp)) / den_a
          da_dt   = 1.0_wp / den_a
          dfx_dx2 = X2S2 * dfx_dp + dfx_da * da_dx2
          dfx_dt  = dfx_da * da_dt
          zk(i)   = zk(i) - X_FACTOR_C * r43 * fx
          vr(i)   = vr(i) - X_FACTOR_C * r13 * ((4.0_wp/3.0_wp)*fx - (8.0_wp/3.0_wp)*x2*dfx_dx2 - (5.0_wp/3.0_wp)*t*dfx_dt)
          vs(i)   = vs(i) - (X_FACTOR_C / r43) * dfx_dx2
          vt(i)   = vt(i) - (X_FACTOR_C / r13) * dfx_dt
        end if
      end do
    end if
  end subroutine x_r2scan_01

  !-----------------------------------------------------------------------------
  ! x_b97mv_01: Vectorized single-spin B97M-rV (omega=0) and wB97M-V (omega=0.3)
  !   semilocal meta-GGA exchange (ideriv = 0, 1).
  !   Refs: Mardirossian & Head-Gordon, JCP 142, 074111 (2015); JCP 144, 214110
  !   (2016). Adds into (zk, vr, vs, vt).
  !-----------------------------------------------------------------------------
  pure subroutine x_b97mv_01(ideriv, omega, npar, cx, nx, mx, n, rho, sig, tau, zk, vr, vs, vt)
    integer,  intent(in)    :: ideriv, npar, nx(npar), mx(npar), n
    real(wp), intent(in)    :: omega, cx(npar), rho(n), sig(n), tau(n)
    real(wp), intent(inout) :: zk(n), vr(n), vs(n), vt(n)
    real(wp) :: att_c, r, r13, r43, r53, x2, t, invkt, v_w, dv_dt
    real(wp) :: g, dg_dx2, dg_dv, att_a, att_f, datt, d2, fx, dfx_dr13, dfx_dx2, dfx_dt
    integer  :: i

    att_c = omega / (2.0_wp * (6.0_wp * PI * PI)**(1.0_wp/3.0_wp))

    if (omega == 0.0_wp) then
      ! Pure B97M-rV / B97M-V exchange (no range separation)
      if (ideriv == 0) then
        do i = 1, n
          r = rho(i)
          if (r > MGGA_TOL) then
            r13 = r**(1.0_wp/3.0_wp); r43 = r13 * r; r53 = r43 * r13
            x2  = sig(i) / (r43 * r43)
            t   = tau(i) / r53
            v_w = 2.0_wp * K_FACTOR_C / (K_FACTOR_C + t)
            call b97mv_g_01(0.004_wp, npar, cx, nx, mx, x2, v_w, g, dg_dx2, dg_dv)
            zk(i) = zk(i) - X_FACTOR_C * r43 * g
          end if
        end do
      else
        do i = 1, n
          r = rho(i)
          if (r > MGGA_TOL) then
            r13   = r**(1.0_wp/3.0_wp); r43 = r13 * r; r53 = r43 * r13
            x2    = sig(i) / (r43 * r43)
            t     = tau(i) / r53
            invkt = 1.0_wp / (K_FACTOR_C + t)
            v_w   = 2.0_wp * K_FACTOR_C * invkt
            dv_dt = -v_w * invkt
            call b97mv_g_01(0.004_wp, npar, cx, nx, mx, x2, v_w, fx, dfx_dx2, dg_dv)
            dfx_dt = dg_dv * dv_dt
            zk(i)  = zk(i) - X_FACTOR_C * r43 * fx
            vr(i)  = vr(i) - X_FACTOR_C * r13 * ((4.0_wp/3.0_wp)*fx - (8.0_wp/3.0_wp)*x2*dfx_dx2 - (5.0_wp/3.0_wp)*t*dfx_dt)
            vs(i)  = vs(i) - (X_FACTOR_C / r43) * dfx_dx2
            vt(i)  = vt(i) - (X_FACTOR_C / r13) * dfx_dt
          end if
        end do
      end if
    else
      ! Range-separated wB97M-V semilocal exchange (omega > 0)
      if (ideriv == 0) then
        do i = 1, n
          r = rho(i)
          if (r > MGGA_TOL) then
            r13   = r**(1.0_wp/3.0_wp); r43 = r13 * r; r53 = r43 * r13
            x2    = sig(i) / (r43 * r43)
            t     = tau(i) / r53
            v_w   = 2.0_wp * K_FACTOR_C / (K_FACTOR_C + t)
            att_a = att_c / r13
            call eval_attenuation_erf(att_a, att_f, datt, d2)
            call b97mv_g_01(0.004_wp, npar, cx, nx, mx, x2, v_w, g, dg_dx2, dg_dv)
            zk(i) = zk(i) - X_FACTOR_C * r43 * att_f * g
          end if
        end do
      else
        do i = 1, n
          r = rho(i)
          if (r > MGGA_TOL) then
            r13   = r**(1.0_wp/3.0_wp); r43 = r13 * r; r53 = r43 * r13
            x2    = sig(i) / (r43 * r43)
            t     = tau(i) / r53
            invkt = 1.0_wp / (K_FACTOR_C + t)
            v_w   = 2.0_wp * K_FACTOR_C * invkt
            dv_dt = -v_w * invkt
            att_a = att_c / r13
            call eval_attenuation_erf(att_a, att_f, datt, d2)
            call b97mv_g_01(0.004_wp, npar, cx, nx, mx, x2, v_w, g, dg_dx2, dg_dv)
            fx       = att_f * g
            dfx_dr13 = -datt * (att_a / r13) * g
            dfx_dx2  = att_f * dg_dx2
            dfx_dt   = att_f * dg_dv * dv_dt
            zk(i)    = zk(i) - X_FACTOR_C * r43 * fx
            vr(i)    = vr(i) - X_FACTOR_C * r13 * ((4.0_wp/3.0_wp)*fx + (1.0_wp/3.0_wp)*r13*dfx_dr13 &
                                                   - (8.0_wp/3.0_wp)*x2*dfx_dx2 - (5.0_wp/3.0_wp)*t*dfx_dt)
            vs(i)    = vs(i) - (X_FACTOR_C / r43) * dfx_dx2
            vt(i)    = vt(i) - (X_FACTOR_C / r13) * dfx_dt
          end if
        end do
      end if
    end if
  end subroutine x_b97mv_01

  !-----------------------------------------------------------------------------
  ! x_m062x_01: Vectorized single-spin M06-2X semilocal meta-GGA exchange
  !   (excluding 54% HF exchange; ideriv = 0, 1).
  !   Ref: Zhao & Truhlar, Theor. Chem. Acc. 120, 215 (2008).
  !   Adds into (zk, vr, vs, vt).
  !-----------------------------------------------------------------------------
  pure subroutine x_m062x_01(ideriv, n, rho, sig, tau, zk, vr, vs, vt)
    integer,  intent(in)    :: ideriv, n
    real(wp), intent(in)    :: rho(n), sig(n), tau(n)
    real(wp), intent(inout) :: zk(n), vr(n), vs(n), vt(n)
    real(wp) :: b_xa(12), r, r13, r43, r53, x2, p, t, den, ratio, fpbe, dfpbe_dx2
    real(wp) :: pw, dpw_dt, fx, dfx_dx2, dfx_dt
    integer  :: i

    call shift_poly_w_to_v(12, M062X_XA, b_xa)

    if (ideriv == 0) then
      do i = 1, n
        r = rho(i)
        if (r > MGGA_TOL) then
          r13  = r**(1.0_wp/3.0_wp); r43 = r13 * r; r53 = r43 * r13
          p    = X2S2 * sig(i) / (r43 * r43)
          t    = tau(i) / r53
          fpbe = 1.0_wp + (KAPPA_PBE * MU_PBE * p) / (KAPPA_PBE + MU_PBE * p)
          call poly_w_01(12, M062X_XA, b_xa, t, pw, dpw_dt)
          zk(i) = zk(i) - X_FACTOR_C * r43 * fpbe * pw
        end if
      end do
    else
      do i = 1, n
        r = rho(i)
        if (r > MGGA_TOL) then
          r13       = r**(1.0_wp/3.0_wp); r43 = r13 * r; r53 = r43 * r13
          x2        = sig(i) / (r43 * r43)
          p         = X2S2 * x2
          t         = tau(i) / r53
          den       = KAPPA_PBE + MU_PBE * p
          ratio     = KAPPA_PBE / den
          fpbe      = 1.0_wp + MU_PBE * p * ratio
          dfpbe_dx2 = X2S2 * MU_PBE * ratio * ratio
          call poly_w_01(12, M062X_XA, b_xa, t, pw, dpw_dt)
          fx      = fpbe * pw
          dfx_dx2 = dfpbe_dx2 * pw
          dfx_dt  = fpbe * dpw_dt
          zk(i)   = zk(i) - X_FACTOR_C * r43 * fx
          vr(i)   = vr(i) - X_FACTOR_C * r13 * ((4.0_wp/3.0_wp)*fx - (8.0_wp/3.0_wp)*x2*dfx_dx2 - (5.0_wp/3.0_wp)*t*dfx_dt)
          vs(i)   = vs(i) - (X_FACTOR_C / r43) * dfx_dx2
          vt(i)   = vt(i) - (X_FACTOR_C / r13) * dfx_dt
        end if
      end do
    end if
  end subroutine x_m062x_01

  !-----------------------------------------------------------------------------
  ! x_mn15_01: Vectorized single-spin MN15-L and MN15 semilocal meta-GGA
  !   exchange (parameterized by 40-coefficient table c_mn; ideriv = 0, 1).
  !   Refs: Yu, He, Truhlar, JCTC 12, 1280 (2016); Chem. Sci. 7, 5032 (2016).
  !   Adds into (zk, vr, vs, vt).
  !-----------------------------------------------------------------------------
  pure subroutine x_mn15_01(ideriv, c_mn, n, rho, sig, tau, zk, vr, vs, vt)
    integer,  intent(in)    :: ideriv, n
    real(wp), intent(in)    :: c_mn(40), rho(n), sig(n), tau(n)
    real(wp), intent(inout) :: zk(n), vr(n), vs(n), vt(n)
    real(wp) :: b1(6), b2(5), b3(4), b4(3), b5(5), b6(4), b7(3), b8(4), b9(3), b10(3)
    real(wp) :: r, r13, r43, r53, x2, t, gx, inv1p, ux, dux_dx2, d_v, vx, dvx_dr13
    real(wp) :: p1, p2, p3, p4, p5, p6, p7, p8, p9, p10
    real(wp) :: dp1, dp2, dp3, dp4, dp5, dp6, dp7, dp8, dp9, dp10
    real(wp) :: q0, q1, q2, q3, fx, dfx_dux, dfx_dvx, dfx_dr13, dfx_dx2, dfx_dt
    integer  :: i

    ! Pre-shift all 10 w-polynomials once per batch for cancellation-free v < 0.2 branch
    call shift_poly_w_to_v(6, c_mn(1:6),   b1)
    call shift_poly_w_to_v(5, c_mn(7:11),  b2)
    call shift_poly_w_to_v(4, c_mn(12:15), b3)
    call shift_poly_w_to_v(3, c_mn(16:18), b4)
    call shift_poly_w_to_v(5, c_mn(19:23), b5)
    call shift_poly_w_to_v(4, c_mn(24:27), b6)
    call shift_poly_w_to_v(3, c_mn(28:30), b7)
    call shift_poly_w_to_v(4, c_mn(31:34), b8)
    call shift_poly_w_to_v(3, c_mn(35:37), b9)
    call shift_poly_w_to_v(3, c_mn(38:40), b10)

    if (ideriv == 0) then
      do i = 1, n
        r = rho(i)
        if (r > MGGA_TOL) then
          r13   = r**(1.0_wp/3.0_wp); r43 = r13 * r; r53 = r43 * r13
          x2    = sig(i) / (r43 * r43)
          t     = tau(i) / r53
          gx    = 0.004_wp * x2
          inv1p = 1.0_wp / (1.0_wp + gx)
          if (gx < 1.0_wp) then; ux = gx * inv1p; else; ux = 1.0_wp - inv1p; end if
          vx = (2.5_wp * r13) / (2.5_wp * r13 + 1.0_wp)
          call poly_w_01(6, c_mn(1:6),   b1,  t, p1,  dp1)
          call poly_w_01(5, c_mn(7:11),  b2,  t, p2,  dp2)
          call poly_w_01(4, c_mn(12:15), b3,  t, p3,  dp3)
          call poly_w_01(3, c_mn(16:18), b4,  t, p4,  dp4)
          call poly_w_01(5, c_mn(19:23), b5,  t, p5,  dp5)
          call poly_w_01(4, c_mn(24:27), b6,  t, p6,  dp6)
          call poly_w_01(3, c_mn(28:30), b7,  t, p7,  dp7)
          call poly_w_01(4, c_mn(31:34), b8,  t, p8,  dp8)
          call poly_w_01(3, c_mn(35:37), b9,  t, p9,  dp9)
          call poly_w_01(3, c_mn(38:40), b10, t, p10, dp10)
          fx    = (p1 + ux*(p2 + ux*(p3 + ux*p4))) &
                + vx*((p5 + ux*(p6 + ux*p7)) + vx*((p8 + ux*p9) + vx*p10))
          zk(i) = zk(i) - X_FACTOR_C * r43 * fx
        end if
      end do
    else
      do i = 1, n
        r = rho(i)
        if (r > MGGA_TOL) then
          r13     = r**(1.0_wp/3.0_wp); r43 = r13 * r; r53 = r43 * r13
          x2      = sig(i) / (r43 * r43)
          t       = tau(i) / r53
          gx      = 0.004_wp * x2
          inv1p   = 1.0_wp / (1.0_wp + gx)
          if (gx < 1.0_wp) then; ux = gx * inv1p; else; ux = 1.0_wp - inv1p; end if
          dux_dx2 = 0.004_wp * inv1p * inv1p
          d_v     = 1.0_wp / (2.5_wp * r13 + 1.0_wp)
          vx      = 2.5_wp * r13 * d_v
          dvx_dr13 = 2.5_wp * d_v * d_v
          call poly_w_01(6, c_mn(1:6),   b1,  t, p1,  dp1)
          call poly_w_01(5, c_mn(7:11),  b2,  t, p2,  dp2)
          call poly_w_01(4, c_mn(12:15), b3,  t, p3,  dp3)
          call poly_w_01(3, c_mn(16:18), b4,  t, p4,  dp4)
          call poly_w_01(5, c_mn(19:23), b5,  t, p5,  dp5)
          call poly_w_01(4, c_mn(24:27), b6,  t, p6,  dp6)
          call poly_w_01(3, c_mn(28:30), b7,  t, p7,  dp7)
          call poly_w_01(4, c_mn(31:34), b8,  t, p8,  dp8)
          call poly_w_01(3, c_mn(35:37), b9,  t, p9,  dp9)
          call poly_w_01(3, c_mn(38:40), b10, t, p10, dp10)
          q0       = p1 + ux*(p2 + ux*(p3 + ux*p4))
          q1       = p5 + ux*(p6 + ux*p7)
          q2       = p8 + ux*p9
          q3       = p10
          fx       = q0 + vx*(q1 + vx*(q2 + vx*q3))
          dfx_dux  = (p2 + ux*(2.0_wp*p3 + 3.0_wp*ux*p4)) + vx*((p6 + 2.0_wp*ux*p7) + vx*p9)
          dfx_dvx  = q1 + vx*(2.0_wp*q2 + 3.0_wp*vx*q3)
          dfx_dt   = (dp1 + ux*(dp2 + ux*(dp3 + ux*dp4))) &
                   + vx*((dp5 + ux*(dp6 + ux*dp7)) + vx*((dp8 + ux*dp9) + vx*dp10))
          dfx_dr13 = dfx_dvx * dvx_dr13
          dfx_dx2  = dfx_dux * dux_dx2
          zk(i)    = zk(i) - X_FACTOR_C * r43 * fx
          vr(i)    = vr(i) - X_FACTOR_C * r13 * ((4.0_wp/3.0_wp)*fx + (1.0_wp/3.0_wp)*r13*dfx_dr13 &
                                                 - (8.0_wp/3.0_wp)*x2*dfx_dx2 - (5.0_wp/3.0_wp)*t*dfx_dt)
          vs(i)    = vs(i) - (X_FACTOR_C / r43) * dfx_dx2
          vt(i)    = vt(i) - (X_FACTOR_C / r13) * dfx_dt
        end if
      end do
    end if
  end subroutine x_mn15_01

  !-----------------------------------------------------------------------------
  ! eval_x_spin_batch_01: Hoisted batch dispatcher for all 15 single-spin
  !   exchange functionals (ideriv = 0, 1). Adds contribution into (zk,vr,vs,vt).
  !-----------------------------------------------------------------------------
  pure subroutine eval_x_spin_batch_01(x_id, ideriv, n, rho, sig, tau, zk, vr, vs, vt)
    integer,  intent(in)    :: x_id, ideriv, n
    real(wp), intent(in)    :: rho(n), sig(n), tau(n)
    real(wp), intent(inout) :: zk(n), vr(n), vs(n), vt(n)
    select case (x_id)
    case (XC_X_LDA);     call x_lda_01(ideriv, n, rho, zk, vr)
    case (XC_X_B88);     call x_b88_01(ideriv, n, rho, sig, zk, vr, vs)
    case (XC_X_PBE);     call x_pbe_01(ideriv, n, rho, sig, zk, vr, vs)
    case (XC_X_PW91);    call x_pw91_01(ideriv, n, rho, sig, zk, vr, vs)
    case (XC_X_B97);     call x_b97_01(ideriv, n, B97_CX, rho, sig, zk, vr, vs)
    case (XC_X_HCTH407); call x_b97_01(ideriv, n, HCTH407_CX, rho, sig, zk, vr, vs)
    case (XC_X_WB97XD);  call x_wb97xd_01(ideriv, n, rho, sig, zk, vr, vs)
    case (XC_X_TPSS);    call x_tpss_01(ideriv, 0, n, rho, sig, tau, zk, vr, vs, vt)
    case (XC_X_REVTPSS); call x_tpss_01(ideriv, 1, n, rho, sig, tau, zk, vr, vs, vt)
    case (XC_X_R2SCAN);  call x_r2scan_01(ideriv, n, rho, sig, tau, zk, vr, vs, vt)
    case (XC_X_B97MRV);  call x_b97mv_01(ideriv, 0.0_wp,       5, B97MV_CX,  B97MV_NX,  B97MV_MX,  n, rho, sig, tau, zk, vr, vs, vt)
    case (XC_X_WB97MV);  call x_b97mv_01(ideriv, WB97MV_OMEGA, 3, WB97MV_CX, WB97MV_NX, WB97MV_MX, n, rho, sig, tau, zk, vr, vs, vt)
    case (XC_X_M062X);   call x_m062x_01(ideriv, n, rho, sig, tau, zk, vr, vs, vt)
    case (XC_X_MN15L);   call x_mn15_01(ideriv, MN15L_XC, n, rho, sig, tau, zk, vr, vs, vt)
    case (XC_X_MN15);    call x_mn15_01(ideriv, MN15_XC,  n, rho, sig, tau, zk, vr, vs, vt)
    end select
  end subroutine eval_x_spin_batch_01

  !=============================================================================
  ! Section 8: Fast Vectorized Analytical Correlation Building Blocks & Kernels
  !            (ideriv = 0 and ideriv = 1; flat loops, zero AD overhead)
  !
  ! Design:
  !   * Covers all 16 correlation functionals for both RKS (zeta = 0 fast path)
  !     and UKS (general spin densities rhoa, rhob) using flat SIMD-vectorizable
  !     `do i = 1, n` loops and layered analytical / reverse-mode 1st derivatives.
  !   * Every correlation kernel ADDS its contribution into (zk, vrho*, vsig*, vtau*).
  !=============================================================================

  !-----------------------------------------------------------------------------
  ! f_zeta_01: Spin-interpolation function f(z) = [(1+z)^(4/3)+(1-z)^(4/3)-2] /
  !   (2^(4/3)-2) and its 1st derivative df/dz (Perdew & Wang 1992).
  !-----------------------------------------------------------------------------
  pure subroutine f_zeta_01(z, fz, dfz)
    real(wp), intent(in)  :: z
    real(wp), intent(out) :: fz, dfz
    real(wp), parameter :: INV_DEN = 1.0_wp / (CBRT2_4 - 2.0_wp)
    real(wp) :: opz, omz, op13, om13
    opz  = max(1.0_wp + z, 0.0_wp)
    omz  = max(1.0_wp - z, 0.0_wp)
    op13 = opz**(1.0_wp/3.0_wp)
    om13 = omz**(1.0_wp/3.0_wp)
    fz   = (opz*op13 + omz*om13 - 2.0_wp) * INV_DEN
    dfz  = (4.0_wp/3.0_wp) * (op13 - om13) * INV_DEN
  end subroutine f_zeta_01

  !-----------------------------------------------------------------------------
  ! f_zeta_k_01: Kinetic spin-scaling factor ds(z) = 0.5*[(1+z)^(5/3)+(1-z)^(5/3)]
  !   and its 1st derivative d(ds)/dz (used in P86 and r2SCAN correlation).
  !-----------------------------------------------------------------------------
  pure subroutine f_zeta_k_01(z, fzk, dfzk)
    real(wp), intent(in)  :: z
    real(wp), intent(out) :: fzk, dfzk
    real(wp) :: opz, omz, op23, om23
    opz  = max(1.0_wp + z, 0.0_wp)
    omz  = max(1.0_wp - z, 0.0_wp)
    op23 = opz**(2.0_wp/3.0_wp)
    om23 = omz**(2.0_wp/3.0_wp)
    fzk  = 0.5_wp * (opz*op23 + omz*om23)
    dfzk = (5.0_wp/6.0_wp) * (op23 - om23)
  end subroutine f_zeta_k_01

  !-----------------------------------------------------------------------------
  ! mphi_01: Spin-scaling factor phi(z) = 0.5*[(1+z)^(2/3)+(1-z)^(2/3)]
  !   and its 1st derivative d(phi)/dz (used in PBE, PW91, TPSS, r2SCAN).
  !-----------------------------------------------------------------------------
  pure subroutine mphi_01(z, phi, dphi)
    real(wp), intent(in)  :: z
    real(wp), intent(out) :: phi, dphi
    real(wp) :: opz, omz, op13, om13
    opz  = max(1.0_wp + z, 0.0_wp)
    omz  = max(1.0_wp - z, 0.0_wp)
    op13 = opz**(1.0_wp/3.0_wp)
    om13 = omz**(1.0_wp/3.0_wp)
    phi  = 0.5_wp * (op13*op13 + om13*om13)
    if (op13 > 0.0_wp .and. om13 > 0.0_wp) then
      dphi = (1.0_wp/3.0_wp) * (1.0_wp/op13 - 1.0_wp/om13)
    else
      dphi = 0.0_wp
    end if
  end subroutine mphi_01

  !-----------------------------------------------------------------------------
  ! pw92_g_01: Perdew-Wang 1992 auxiliary function G(rs) and dG/drs.
  !   imod = 0 (original PRB 45, 13244 (1992) constants) or 1 (modified high-prec).
  !   k = 1 (paramagnetic ec0), 2 (ferromagnetic ec1), 3 (spin stiffness -ac).
  !-----------------------------------------------------------------------------
  pure subroutine pw92_g_01(imod, k, rs, g, dg)
    integer,  intent(in)  :: imod, k
    real(wp), intent(in)  :: rs
    real(wp), intent(out) :: g, dg
    real(wp) :: a, al, sq, q, dq, lg
    if (imod == 0) then; a = PW92_A0(k); else; a = PW92_A1(k); end if
    al = PW92_AL(k)
    sq = sqrt(rs)
    q  = sq*(PW92_B1(k) + sq*(PW92_B2(k) + sq*(PW92_B3(k) + sq*PW92_B4(k))))
    dq = 0.5_wp*PW92_B1(k)/sq + PW92_B2(k) + 1.5_wp*PW92_B3(k)*sq + 2.0_wp*PW92_B4(k)*rs
    lg = sc_log1p(1.0_wp / (2.0_wp * a * q))
    g  = -2.0_wp * a * (1.0_wp + al * rs) * lg
    dg = -2.0_wp * a * al * lg + 2.0_wp * a * (1.0_wp + al * rs) * dq / (q * (1.0_wp + 2.0_wp * a * q))
  end subroutine pw92_g_01

  !-----------------------------------------------------------------------------
  ! pw92_g_012: Perdew-Wang 1992 auxiliary function G(rs), dG/drs, and d2G/drs2
  !   (2nd rs-derivative is needed for the 1st derivative of r2SCAN's dy term).
  !-----------------------------------------------------------------------------
  pure subroutine pw92_g_012(imod, k, rs, g, dg, d2g)
    integer,  intent(in)  :: imod, k
    real(wp), intent(in)  :: rs
    real(wp), intent(out) :: g, dg, d2g
    real(wp) :: a, al, sq, q, dq, d2q, lg, d, dd
    if (imod == 0) then; a = PW92_A0(k); else; a = PW92_A1(k); end if
    al  = PW92_AL(k)
    sq  = sqrt(rs)
    q   = sq*(PW92_B1(k) + sq*(PW92_B2(k) + sq*(PW92_B3(k) + sq*PW92_B4(k))))
    dq  = 0.5_wp*PW92_B1(k)/sq + PW92_B2(k) + 1.5_wp*PW92_B3(k)*sq + 2.0_wp*PW92_B4(k)*rs
    d2q = -0.25_wp*PW92_B1(k)/(rs*sq) + 0.75_wp*PW92_B3(k)/sq + 2.0_wp*PW92_B4(k)
    lg  = sc_log1p(1.0_wp / (2.0_wp * a * q))
    d   = q * (1.0_wp + 2.0_wp * a * q)
    dd  = (1.0_wp + 4.0_wp * a * q) * dq
    g   = -2.0_wp * a * (1.0_wp + al * rs) * lg
    dg  = -2.0_wp * a * al * lg + 2.0_wp * a * (1.0_wp + al * rs) * dq / d
    d2g =  4.0_wp * a * al * dq / d + 2.0_wp * a * (1.0_wp + al * rs) * (d2q * d - dq * dd) / (d * d)
  end subroutine pw92_g_012

  !-----------------------------------------------------------------------------
  ! pw92_eps_01: Full spin-polarized PW92 LDA correlation energy per electron
  !   ec(rs, z) and exact partial derivatives dec/drs and dec/dz.
  !-----------------------------------------------------------------------------
  pure subroutine pw92_eps_01(imod, rs, z, ec, dec_drs, dec_dz)
    integer,  intent(in)  :: imod
    real(wp), intent(in)  :: rs, z
    real(wp), intent(out) :: ec, dec_drs, dec_dz
    real(wp) :: g1, dg1, g2, dg2, g3, dg3, fz, dfz, inv_fz20, z3, z4, diff
    call pw92_g_01(imod, 1, rs, g1, dg1)
    call pw92_g_01(imod, 2, rs, g2, dg2)
    call pw92_g_01(imod, 3, rs, g3, dg3)
    call f_zeta_01(z, fz, dfz)
    if (imod == 0) then; inv_fz20 = 1.0_wp / PW92_FZ20_0; else; inv_fz20 = 1.0_wp / PW92_FZ20_1; end if
    z3      = z * z * z
    z4      = z3 * z
    diff    = g2 - g1 + g3 * inv_fz20
    ec      = g1 + z4 * fz * diff - fz * g3 * inv_fz20
    dec_drs = dg1 + z4 * fz * (dg2 - dg1 + dg3 * inv_fz20) - fz * dg3 * inv_fz20
    dec_dz  = (4.0_wp * z3 * fz + z4 * dfz) * diff - dfz * g3 * inv_fz20
  end subroutine pw92_eps_01

  !-----------------------------------------------------------------------------
  ! pw92_stoll_perp_vol_01: Antiparallel Stoll PW92 correlation energy density
  !   per unit volume, f_ab = rho*ec(rhoa,rhob) - rhoa*ec(rhoa,0) - rhob*ec(0,rhob),
  !   and (when ideriv > 0) exact partial derivatives df_ab/drhoa, df_ab/drhob.
  !   Uses cancellation-free expm1/log1p formulation when 2*min(ra,rb)/rho < 0.1.
  !-----------------------------------------------------------------------------
  pure subroutine pw92_stoll_perp_vol_01(ideriv, imod, ra_in, rb_in, fc_ab, df_dra, df_drb)
    integer,  intent(in)  :: ideriv, imod
    real(wp), intent(in)  :: ra_in, rb_in
    real(wp), intent(out) :: fc_ab, df_dra, df_drb
    real(wp) :: ra, rb, rho, rs, z, d, t, rsa, rsb, ec, dec_drs, dec_dz, vbase
    real(wp) :: g1, dg1, g2, dg2, g3, dg3, g2a, dg2a, g2b, dg2b
    real(wp) :: inv_fz20, a2, al2, sq, sqa, fzdif1, fz, omz4, diffg, coef1
    real(wp) :: p12, p1, p32, p2, qdif, q0, dq0, qa, dqa, lg0, dlg0, denw, w, lw, wpos, gdif2
    real(wp) :: eperp, dfz_dt, dfz_dd, domz4_dd, dqdif_drs, ddenw_drs, dw_drs, dgdif2_drs
    real(wp) :: dqdif_dt, ddenw_dt, dw_dt, dgdif2_dt, de_drs, de_dt, de_dd, de_dd_tot, tmp
    logical  :: swapped

    if (ra_in <= DENS_TOL .or. rb_in <= DENS_TOL) then
      fc_ab = 0.0_wp; df_dra = 0.0_wp; df_drb = 0.0_wp
      return
    end if
    rho = ra_in + rb_in
    rs  = RS_FACTOR * (rho**(-1.0_wp/3.0_wp))
    d   = 2.0_wp * min(ra_in, rb_in) / rho

    if (d >= 0.1_wp) then
      z   = (ra_in - rb_in) / rho
      rsa = RS_FACTOR * (ra_in**(-1.0_wp/3.0_wp))
      rsb = RS_FACTOR * (rb_in**(-1.0_wp/3.0_wp))
      call pw92_eps_01(imod, rs, z, ec, dec_drs, dec_dz)
      call pw92_g_01(imod, 2, rsa, g2a, dg2a)
      call pw92_g_01(imod, 2, rsb, g2b, dg2b)
      fc_ab  = rho * ec - ra_in * g2a - rb_in * g2b
      if (ideriv > 0) then
        vbase  = ec - (1.0_wp/3.0_wp) * rs * dec_drs
        df_dra = (vbase + (1.0_wp - z) * dec_dz) - (g2a - (1.0_wp/3.0_wp) * rsa * dg2a)
        df_drb = (vbase - (1.0_wp + z) * dec_dz) - (g2b - (1.0_wp/3.0_wp) * rsb * dg2b)
      else
        df_dra = 0.0_wp; df_drb = 0.0_wp
      end if
    else
      if (ra_in >= rb_in) then
        ra = ra_in; rb = rb_in; swapped = .false.
      else
        ra = rb_in; rb = ra_in; swapped = .true.
      end if
      z   = 1.0_wp - d
      t   = sc_log1p(-0.5_wp * d)
      rsa = rs * exp(-t / 3.0_wp)
      rsb = RS_FACTOR * (rb**(-1.0_wp/3.0_wp))
      if (imod == 0) then
        inv_fz20 = 1.0_wp / PW92_FZ20_0; a2 = PW92_A0(2)
      else
        inv_fz20 = 1.0_wp / PW92_FZ20_1; a2 = PW92_A1(2)
      end if
      al2 = PW92_AL(2)
      call pw92_g_01(imod, 1, rs,  g1,  dg1)
      call pw92_g_01(imod, 2, rs,  g2,  dg2)
      call pw92_g_01(imod, 3, rs,  g3,  dg3)
      call pw92_g_01(imod, 2, rsa, g2a, dg2a)
      call pw92_g_01(imod, 2, rsb, g2b, dg2b)

      fzdif1 = (CBRT2_4 * sc_expm1((4.0_wp/3.0_wp)*t) + d**(4.0_wp/3.0_wp)) / (CBRT2_4 - 2.0_wp)
      fz     = 1.0_wp + fzdif1
      omz4   = d * (2.0_wp - d) * (1.0_wp + z * z)
      sq     = sqrt(rs)
      sqa    = sqrt(rsa)
      p12    = -sq * sc_expm1(-t / 6.0_wp)
      p1     = -rs * sc_expm1(-t / 3.0_wp)
      p32    = -(rs * sq) * sc_expm1(-0.5_wp * t)
      p2     = -(rs * rs) * sc_expm1(-(2.0_wp/3.0_wp) * t)
      qdif   = PW92_B1(2)*p12 + PW92_B2(2)*p1 + PW92_B3(2)*p32 + PW92_B4(2)*p2
      q0     = sq  * (PW92_B1(2) + sq *(PW92_B2(2) + sq *(PW92_B3(2) + sq *PW92_B4(2))))
      dq0    = 0.5_wp*PW92_B1(2)/sq  + PW92_B2(2) + 1.5_wp*PW92_B3(2)*sq  + 2.0_wp*PW92_B4(2)*rs
      qa     = sqa * (PW92_B1(2) + sqa*(PW92_B2(2) + sqa*(PW92_B3(2) + sqa*PW92_B4(2))))
      dqa    = 0.5_wp*PW92_B1(2)/sqa + PW92_B2(2) + 1.5_wp*PW92_B3(2)*sqa + 2.0_wp*PW92_B4(2)*rsa
      lg0    = sc_log1p(1.0_wp / (2.0_wp * a2 * q0))
      dlg0   = -dq0 / (q0 * (1.0_wp + 2.0_wp * a2 * q0))
      denw   = (1.0_wp + 2.0_wp * a2 * qa) * q0
      w      = -qdif / denw
      wpos   = max(w, 0.0_wp)
      lw     = sc_log1p(wpos)
      gdif2  = -2.0_wp * a2 * (al2 * p1 * lg0 + (1.0_wp + al2 * rsa) * lw)

      coef1  = fzdif1 - omz4 * fz
      diffg  = g2 - g1 + g3 * inv_fz20
      eperp  = coef1 * diffg - fzdif1 * g3 * inv_fz20 + gdif2 + 0.5_wp * d * (g2a - g2b)
      fc_ab  = rho * eperp
      if (ideriv == 0) then
        df_dra = 0.0_wp; df_drb = 0.0_wp
        return
      end if

      ! Cancellation-free derivatives of eperp w.r.t. (rs, t, d, rsb)
      dqdif_drs  = (0.5_wp*PW92_B1(2)*p12 + PW92_B2(2)*p1 + 1.5_wp*PW92_B3(2)*p32 + 2.0_wp*PW92_B4(2)*p2) / rs
      ddenw_drs  = (1.0_wp + 2.0_wp*a2*qa)*dq0 + 2.0_wp*a2*dqa*(rsa/rs)*q0
      dw_drs     = (-dqdif_drs - w * ddenw_drs) / denw
      dgdif2_drs = -2.0_wp*a2 * (al2*((p1/rs)*lg0 + p1*dlg0) + al2*(rsa/rs)*lw &
                   + (1.0_wp + al2*rsa)*merge(dw_drs/(1.0_wp + wpos), 0.0_wp, w > 0.0_wp))
      de_drs     = coef1*(dg2 - dg1 + dg3*inv_fz20) - fzdif1*dg3*inv_fz20 + dgdif2_drs + 0.5_wp*d*dg2a*(rsa/rs)

      dfz_dt     = (4.0_wp/3.0_wp) * CBRT2_4 * exp((4.0_wp/3.0_wp)*t) / (CBRT2_4 - 2.0_wp)
      dqdif_dt   = (PW92_B1(2)/6.0_wp)*sqa + (PW92_B2(2)/3.0_wp)*rsa &
                 + (PW92_B3(2)/2.0_wp)*rsa*sqa + (2.0_wp*PW92_B4(2)/3.0_wp)*rsa*rsa
      ddenw_dt   = 2.0_wp * a2 * dqa * (-rsa/3.0_wp) * q0
      dw_dt      = (-dqdif_dt - w * ddenw_dt) / denw
      dgdif2_dt  = -2.0_wp*a2 * (al2*(rsa/3.0_wp)*lg0 + al2*(-rsa/3.0_wp)*lw &
                   + (1.0_wp + al2*rsa)*merge(dw_dt/(1.0_wp + wpos), 0.0_wp, w > 0.0_wp))
      de_dt      = dfz_dt*((1.0_wp - omz4)*diffg - g3*inv_fz20) + dgdif2_dt - (1.0_wp/6.0_wp)*d*dg2a*rsa

      dfz_dd     = (4.0_wp/3.0_wp) * (d**(1.0_wp/3.0_wp)) / (CBRT2_4 - 2.0_wp)
      domz4_dd   = 4.0_wp * z * z * z
      de_dd      = (dfz_dd*(1.0_wp - omz4) - domz4_dd*fz)*diffg - dfz_dd*g3*inv_fz20 + 0.5_wp*(g2a - g2b)
      de_dd_tot  = de_dd - de_dt / (2.0_wp - d)

      df_dra = eperp - (1.0_wp/3.0_wp)*rs*de_drs - d*de_dd_tot
      df_drb = eperp - (1.0_wp/3.0_wp)*rs*de_drs + (2.0_wp - d)*de_dd_tot + (1.0_wp/3.0_wp)*rsb*dg2b
      if (swapped) then
        tmp = df_dra; df_dra = df_drb; df_drb = tmp
      end if
    end if
  end subroutine pw92_stoll_perp_vol_01

  !-----------------------------------------------------------------------------
  ! vwn5_aux_01: Vosko-Wilk-Nusair (VWN5) LDA correlation auxiliary function
  !   (k=1 paramagnetic, k=2 ferromagnetic, k=3 spin stiffness) and d(val)/drs.
  !-----------------------------------------------------------------------------
  pure subroutine vwn5_aux_01(k, rs, val, dval_drs)
    integer,  intent(in)  :: k
    real(wp), intent(in)  :: rs
    real(wp), intent(out) :: val, dval_drs
    real(wp) :: b, c, x0, x, fx, q, f1, f2, f3, lrs, lx0, dval_dx
    b  = VWN_B(k); c = VWN_C(k); x0 = VWN_X0(k)
    x  = sqrt(rs)
    fx = rs + b*x + c
    q  = sqrt(4.0_wp*c - b*b)
    f1 = 2.0_wp * b / q
    f2 = b * x0 / (x0*x0 + b*x0 + c)
    f3 = 2.0_wp * (2.0_wp*x0 + b) / q
    if (2.0_wp*rs >= fx) then
      lrs = sc_log1p((-b*x - c) / fx)
    else
      lrs = log(rs / fx)
    end if
    if (2.0_wp*(x - x0)**2 >= fx) then
      lx0 = sc_log1p(((x - x0)**2 - fx) / fx)
    else
      lx0 = log((x - x0)**2 / fx)
    end if
    val      = VWN_A(k) * (lrs + (f1 - f2*f3)*atan(q/(2.0_wp*x + b)) - f2*lx0)
    dval_dx  = VWN_A(k) * (2.0_wp/x - (1.0_wp - f2)*(2.0_wp*x + b)/fx &
               - (f1 - f2*f3)*q/(2.0_wp*fx) - 2.0_wp*f2/(x - x0))
    dval_drs = dval_dx / (2.0_wp * x)
  end subroutine vwn5_aux_01

  !-----------------------------------------------------------------------------
  ! pz81_eps_01: Perdew-Zunger 1981 LDA correlation (paramagnetic k=1 or
  !   ferromagnetic k=2) and its 1st derivative dec/drs (base of P86).
  !-----------------------------------------------------------------------------
  pure subroutine pz81_eps_01(k, rs, ec, dec_drs)
    integer,  intent(in)  :: k
    real(wp), intent(in)  :: rs
    real(wp), intent(out) :: ec, dec_drs
    real(wp) :: sq, den, lrs
    if (rs >= 1.0_wp) then
      sq      = sqrt(rs)
      den     = 1.0_wp + PZ_B1(k)*sq + PZ_B2(k)*rs
      ec      = PZ_GAM(k) / den
      dec_drs = -ec * (0.5_wp*PZ_B1(k)/sq + PZ_B2(k)) / den
    else
      lrs     = log(rs)
      ec      = PZ_A(k)*lrs + PZ_B(k) + PZ_C(k)*rs*lrs + PZ_D(k)*rs
      dec_drs = PZ_A(k)/rs + PZ_C(k)*(lrs + 1.0_wp) + PZ_D(k)
    end if
  end subroutine pz81_eps_01

  !-----------------------------------------------------------------------------
  ! pbe_c_core_01: Core PBE (irev=0) and revTPSS/regTPSS (irev=1) correlation
  !   energy per electron ec_tot = ec_lda + ec_h, optional gradient term ec_h
  !   (computed only when need_h is .true.), and (when ideriv > 0) exact 1st
  !   partial derivatives w.r.t. (rs, z, xt2).
  !   If is_constz is .true., uses fixed polarization ipol=0 (z=0) or ipol=1 (z=1).
  !-----------------------------------------------------------------------------
  pure subroutine pbe_c_core_01(ideriv, irev, is_constz, ipol, need_h, rs, z, xt2, &
      ec_tot, dec_drs, dec_dz, dec_dxt2, ec_h, dh_drs, dh_dz, dh_dxt2)
    integer,  intent(in)  :: ideriv, irev, ipol
    logical,  intent(in)  :: is_constz, need_h
    real(wp), intent(in)  :: rs, z, xt2
    real(wp), intent(out) :: ec_tot, dec_drs, dec_dz, dec_dxt2
    real(wp), intent(out) :: ec_h, dh_drs, dh_dz, dh_dxt2
    real(wp) :: phi, dphi, phi2, phi3, dphi3, inv_den_t, t2, dt2_drs, dt2_dz, dt2_dxt2
    real(wp) :: beta_v, db_drs, b_inv_g, ec_lda, de_drs, de_dz, gp3, u, du_drs, du_dz
    real(wp) :: exu, epu, emu, av, dav_drs, dav_dz, y, dy_drs, dy_dz, dy_dxt2
    real(wp) :: q, w, ltot, dl_du, dl_dy, gterm, lh, inv1pg, f1, f2, den_b, inv1pq

    dec_drs = 0.0_wp; dec_dz = 0.0_wp; dec_dxt2 = 0.0_wp
    ec_h = 0.0_wp; dh_drs = 0.0_wp; dh_dz = 0.0_wp; dh_dxt2 = 0.0_wp

    if (is_constz) then
      if (ipol == 0) then; phi = 1.0_wp; else; phi = 1.0_wp / CBRT2; end if
      dphi = 0.0_wp
      call pw92_g_01(1, ipol + 1, rs, ec_lda, de_drs)
      de_dz = 0.0_wp
    else
      call mphi_01(z, phi, dphi)
      call pw92_eps_01(1, rs, z, ec_lda, de_drs, de_dz)
    end if

    phi2      = phi * phi
    phi3      = phi2 * phi
    inv_den_t = 1.0_wp / (16.0_wp * CBRT2_2 * phi2 * rs)
    t2        = xt2 * inv_den_t

    if (irev == 0) then
      beta_v = BETA_PBE
      db_drs = 0.0_wp
    else
      den_b  = 1.0_wp + 0.1778_wp * rs
      beta_v = BETA_PBE * (1.0_wp + 0.1_wp * rs) / den_b
      db_drs = BETA_PBE * (0.1_wp - 0.1778_wp) / (den_b * den_b)
    end if
    b_inv_g = beta_v / GAMMA_PBE

    gp3 = GAMMA_PBE * phi3
    u   = -ec_lda / gp3

    if (ideriv == 0) then
      if (u > 500.0_wp) then
        ec_h   = gp3 * sc_log1p(b_inv_g * t2)
        ec_tot = ec_lda + ec_h
      else
        exu = sc_expm1(u)
        av  = b_inv_g / exu
        y   = av * t2
        if (y > 1.0e100_wp) then
          ec_tot = 0.0_wp
          if (need_h) ec_h = -ec_lda
        else
          q      = 1.0_wp + y + y * y
          ec_tot = gp3 * sc_log1p(sc_expm1(-u) / q)
          if (need_h) then
            if (y < 1.0e6_wp) then
              ec_h = gp3 * sc_log1p(b_inv_g * t2 * (1.0_wp + y) / q)
            else
              ec_h = ec_tot - ec_lda
            end if
          end if
        end if
      end if
      return
    end if

    dphi3    = 3.0_wp * phi2 * dphi
    dt2_drs  = -t2 / rs
    dt2_dz   = -2.0_wp * t2 * dphi / phi
    dt2_dxt2 = inv_den_t
    du_drs   = -de_drs / gp3
    du_dz    = (-de_dz - u * GAMMA_PBE * dphi3) / gp3

    if (u > 500.0_wp) then
      q        = b_inv_g * t2
      lh       = sc_log1p(q)
      ec_h     = gp3 * lh
      inv1pq   = 1.0_wp / (1.0_wp + q)
      dh_drs   = gp3 * inv1pq * ((db_drs / GAMMA_PBE)*t2 + b_inv_g*dt2_drs)
      dh_dz    = GAMMA_PBE*dphi3*lh + gp3 * inv1pq * b_inv_g * dt2_dz
      dh_dxt2  = gp3 * inv1pq * b_inv_g * dt2_dxt2
      ec_tot   = ec_lda + ec_h
      dec_drs  = de_drs + dh_drs
      dec_dz   = de_dz  + dh_dz
      dec_dxt2 = dh_dxt2
    else
      exu     = sc_expm1(u)
      epu     = exp(u)
      av      = b_inv_g / exu
      dav_drs = (db_drs / GAMMA_PBE - av * epu * du_drs) / exu
      dav_dz  = (-av * epu * du_dz) / exu
      y       = av * t2
      if (y > 1.0e100_wp) then
        ec_tot = 0.0_wp
        if (need_h) then
          ec_h = -ec_lda; dh_drs = -de_drs; dh_dz = -de_dz
        end if
      else
        dy_drs   = dav_drs * t2 + av * dt2_drs
        dy_dz    = dav_dz  * t2 + av * dt2_dz
        dy_dxt2  = av * dt2_dxt2
        q        = 1.0_wp + y + y * y
        emu      = exp(-u)
        w        = sc_expm1(-u) / q
        ltot     = sc_log1p(w)
        ec_tot   = gp3 * ltot
        dl_du    = -emu / (q * (1.0_wp + w))
        dl_dy    = -w * (1.0_wp + 2.0_wp*y) / (q * (1.0_wp + w))
        dec_drs  = gp3 * (dl_du * du_drs + dl_dy * dy_drs)
        dec_dz   = GAMMA_PBE * dphi3 * ltot + gp3 * (dl_du * du_dz + dl_dy * dy_dz)
        dec_dxt2 = gp3 * dl_dy * dy_dxt2
        if (need_h) then
          if (y < 1.0e6_wp) then
            gterm   = b_inv_g * t2 * (1.0_wp + y) / q
            lh      = sc_log1p(gterm)
            ec_h    = gp3 * lh
            inv1pg  = 1.0_wp / (1.0_wp + gterm)
            f1      = (1.0_wp + y) / q
            f2      = b_inv_g * t2 * (-y * (2.0_wp + y)) / (q * q)
            dh_drs  = gp3 * inv1pg * (f1*((db_drs/GAMMA_PBE)*t2 + b_inv_g*dt2_drs) + f2*dy_drs)
            dh_dz   = GAMMA_PBE*dphi3*lh + gp3 * inv1pg * (f1*b_inv_g*dt2_dz + f2*dy_dz)
            dh_dxt2 = gp3 * inv1pg * (f1*b_inv_g*dt2_dxt2 + f2*dy_dxt2)
          else
            ec_h    = ec_tot - ec_lda
            dh_drs  = dec_drs - de_drs
            dh_dz   = dec_dz  - de_dz
            dh_dxt2 = dec_dxt2
          end if
        end if
      end if
    end if
  end subroutine pbe_c_core_01

  !-----------------------------------------------------------------------------
  ! c_vwn5_rks_01 / c_vwn5_uks_01: Vectorized VWN5 LDA correlation (ideriv=0,1).
  !   Ref: Vosko, Wilk, Nusair, Can. J. Phys. 58, 1200 (1980).
  !-----------------------------------------------------------------------------
  pure subroutine c_vwn5_rks_01(ideriv, n, rho, zk, vr)
    integer,  intent(in)    :: ideriv, n
    real(wp), intent(in)    :: rho(n)
    real(wp), intent(inout) :: zk(n), vr(n)
    real(wp) :: r, rs, ec, dec
    integer  :: i
    if (ideriv == 0) then
      do i = 1, n
        r = rho(i)
        if (r > DENS_TOL) then
          rs = RS_FACTOR * (r**(-1.0_wp/3.0_wp))
          call vwn5_aux_01(1, rs, ec, dec)
          zk(i) = zk(i) + r * ec
        end if
      end do
    else
      do i = 1, n
        r = rho(i)
        if (r > DENS_TOL) then
          rs = RS_FACTOR * (r**(-1.0_wp/3.0_wp))
          call vwn5_aux_01(1, rs, ec, dec)
          zk(i) = zk(i) + r * ec
          vr(i) = vr(i) + ec - (1.0_wp/3.0_wp) * rs * dec
        end if
      end do
    end if
  end subroutine c_vwn5_rks_01

  pure subroutine c_vwn5_uks_01(ideriv, n, rhoa, rhob, zk, vra, vrb)
    integer,  intent(in)    :: ideriv, n
    real(wp), intent(in)    :: rhoa(n), rhob(n)
    real(wp), intent(inout) :: zk(n), vra(n), vrb(n)
    real(wp), parameter :: INV_FZ20 = 1.0_wp / PW92_FZ20_1
    real(wp) :: ra, rb, rho, rs, z, z3, z4, omz4, fz, dfz
    real(wp) :: e1, de1, e2, de2, e3, de3, ec, dec_drs, dec_dz, vb
    integer  :: i
    do i = 1, n
      ra = rhoa(i); rb = rhob(i)
      if (ra > DENS_TOL .and. rb > DENS_TOL) then
        rho = ra + rb
        z   = (ra - rb) / rho
        rs  = RS_FACTOR * (rho**(-1.0_wp/3.0_wp))
        call vwn5_aux_01(1, rs, e1, de1)
        call vwn5_aux_01(2, rs, e2, de2)
        call vwn5_aux_01(3, rs, e3, de3)
        call f_zeta_01(z, fz, dfz)
        z3   = z * z * z
        z4   = z3 * z
        omz4 = (1.0_wp - z)*(1.0_wp + z)*(1.0_wp + z*z)
        ec   = e1 + e3*fz*omz4*INV_FZ20 + (e2 - e1)*fz*z4
        zk(i) = zk(i) + rho * ec
        if (ideriv > 0) then
          dec_drs = de1 + de3*fz*omz4*INV_FZ20 + (de2 - de1)*fz*z4
          dec_dz  = e3*(dfz*omz4 - 4.0_wp*z3*fz)*INV_FZ20 + (e2 - e1)*(dfz*z4 + 4.0_wp*z3*fz)
          vb      = ec - (1.0_wp/3.0_wp) * rs * dec_drs
          vra(i)  = vra(i) + vb + (1.0_wp - z) * dec_dz
          vrb(i)  = vrb(i) + vb - (1.0_wp + z) * dec_dz
        end if
      else if (ra > DENS_TOL) then
        rs = RS_FACTOR * (ra**(-1.0_wp/3.0_wp))
        call vwn5_aux_01(2, rs, e2, de2)
        zk(i) = zk(i) + ra * e2
        if (ideriv > 0) vra(i) = vra(i) + e2 - (1.0_wp/3.0_wp) * rs * de2
      else if (rb > DENS_TOL) then
        rs = RS_FACTOR * (rb**(-1.0_wp/3.0_wp))
        call vwn5_aux_01(2, rs, e2, de2)
        zk(i) = zk(i) + rb * e2
        if (ideriv > 0) vrb(i) = vrb(i) + e2 - (1.0_wp/3.0_wp) * rs * de2
      end if
    end do
  end subroutine c_vwn5_uks_01

  !-----------------------------------------------------------------------------
  ! c_p86_rks_01 / c_p86_uks_01: Vectorized Perdew 1986 GGA correlation
  !   (PZ81 LDA base, matching legacy DFTxclib.F; ideriv = 0, 1).
  !   Ref: J. P. Perdew, Phys. Rev. B 33, 8822 (1986).
  !-----------------------------------------------------------------------------
  pure subroutine c_p86_rks_01(ideriv, n, rho, sig, zk, vr, vs)
    integer,  intent(in)    :: ideriv, n
    real(wp), intent(in)    :: rho(n), sig(n)
    real(wp), intent(inout) :: zk(n), vr(n), vs(n)
    real(wp), parameter :: C_MPHI = 0.19195_wp * 0.004235_wp
    real(wp) :: r, s, r13, r53, rs, xt2, ec_lda, de_drs
    real(wp) :: numc, denc, dnumc, ddenc, cp86, dcp86, x1sq, mphi, hp86, dh_drs, dh_dxt2
    integer  :: i
    do i = 1, n
      r = rho(i); s = sig(i)
      if (r > DENS_TOL) then
        r13 = r**(1.0_wp/3.0_wp)
        r53 = r * r13 * r13
        rs  = RS_FACTOR / r13
        call pz81_eps_01(1, rs, ec_lda, de_drs)
        if (s <= 1.0e-40_wp) then
          zk(i) = zk(i) + r * ec_lda
          if (ideriv > 0) vr(i) = vr(i) + ec_lda - (1.0_wp/3.0_wp) * rs * de_drs
        else
          xt2   = s / (r * r53)
          numc  = 0.002568_wp + 0.023266_wp*rs + 7.389e-6_wp*rs*rs
          denc  = 1.0_wp + 8.723_wp*rs + 0.472_wp*rs*rs + 0.07389_wp*rs*rs*rs
          cp86  = 0.001667_wp + numc / denc
          x1sq  = (RS_FACTOR * xt2) / rs
          mphi  = C_MPHI * sqrt(x1sq) / cp86
          hp86  = x1sq * exp(-mphi) * cp86
          zk(i) = zk(i) + r * (ec_lda + hp86)
          if (ideriv > 0) then
            dnumc   = 0.023266_wp + 1.4778e-5_wp*rs
            ddenc   = 8.723_wp + 0.944_wp*rs + 0.22167_wp*rs*rs
            dcp86   = (dnumc*denc - numc*ddenc) / (denc * denc)
            dh_drs  = hp86 * ((1.0_wp + mphi)*dcp86/cp86 - (1.0_wp - 0.5_wp*mphi)/rs)
            dh_dxt2 = hp86 * (1.0_wp - 0.5_wp*mphi) / xt2
            vr(i)   = vr(i) + (ec_lda + hp86) - (1.0_wp/3.0_wp)*rs*(de_drs + dh_drs) - (8.0_wp/3.0_wp)*xt2*dh_dxt2
            vs(i)   = vs(i) + dh_dxt2 / r53
          end if
        end if
      end if
    end do
  end subroutine c_p86_rks_01

  pure subroutine c_p86_uks_01(ideriv, n, rhoa, rhob, saa, sab, sbb, zk, vra, vrb, vsaa, vsab, vsbb)
    integer,  intent(in)    :: ideriv, n
    real(wp), intent(in)    :: rhoa(n), rhob(n), saa(n), sab(n), sbb(n)
    real(wp), intent(inout) :: zk(n), vra(n), vrb(n), vsaa(n), vsab(n), vsbb(n)
    real(wp), parameter :: C_MPHI = 0.19195_wp * 0.004235_wp
    real(wp) :: ra, rb, rho, z, r13, r53, rs, stot, xt2
    real(wp) :: e1, de1, e2, de2, fz, dfz, fzk, dfzk, dz, ec_lda, de_drs, de_dz
    real(wp) :: numc, denc, dnumc, ddenc, cp86, dcp86, x1sq, mphi, hp86, dh_drs, dh_dz, dh_dxt2, vb, vs
    integer  :: i
    do i = 1, n
      ra = rhoa(i); rb = rhob(i)
      if (ra > DENS_TOL .and. rb > DENS_TOL) then
        rho  = ra + rb
        z    = (ra - rb) / rho
        r13  = rho**(1.0_wp/3.0_wp)
        r53  = rho * r13 * r13
        rs   = RS_FACTOR / r13
        stot = max(saa(i) + 2.0_wp*sab(i) + sbb(i), 0.0_wp)
        call pz81_eps_01(1, rs, e1, de1)
        call pz81_eps_01(2, rs, e2, de2)
        call f_zeta_01(z, fz, dfz)
        ec_lda = e1 + (e2 - e1) * fz
        if (stot <= 1.0e-40_wp) then
          zk(i) = zk(i) + rho * ec_lda
          if (ideriv > 0) then
            de_drs = de1 + (de2 - de1)*fz
            de_dz  = (e2 - e1)*dfz
            vb     = ec_lda - (1.0_wp/3.0_wp)*rs*de_drs
            vra(i) = vra(i) + vb + (1.0_wp - z)*de_dz
            vrb(i) = vrb(i) + vb - (1.0_wp + z)*de_dz
          end if
        else
          xt2  = stot / (rho * r53)
          call f_zeta_k_01(z, fzk, dfzk)
          dz   = sqrt(fzk)
          numc = 0.002568_wp + 0.023266_wp*rs + 7.389e-6_wp*rs*rs
          denc = 1.0_wp + 8.723_wp*rs + 0.472_wp*rs*rs + 0.07389_wp*rs*rs*rs
          cp86 = 0.001667_wp + numc / denc
          x1sq = (RS_FACTOR * xt2) / rs
          mphi = C_MPHI * sqrt(x1sq) / cp86
          hp86 = x1sq * exp(-mphi) * cp86 / dz
          zk(i) = zk(i) + rho * (ec_lda + hp86)
          if (ideriv > 0) then
            de_drs  = de1 + (de2 - de1)*fz
            de_dz   = (e2 - e1)*dfz
            dnumc   = 0.023266_wp + 1.4778e-5_wp*rs
            ddenc   = 8.723_wp + 0.944_wp*rs + 0.22167_wp*rs*rs
            dcp86   = (dnumc*denc - numc*ddenc) / (denc * denc)
            dh_drs  = hp86 * ((1.0_wp + mphi)*dcp86/cp86 - (1.0_wp - 0.5_wp*mphi)/rs)
            dh_dz   = -hp86 * dfzk / (2.0_wp * fzk)
            dh_dxt2 = hp86 * (1.0_wp - 0.5_wp*mphi) / xt2
            vb      = (ec_lda + hp86) - (1.0_wp/3.0_wp)*rs*(de_drs + dh_drs) - (8.0_wp/3.0_wp)*xt2*dh_dxt2
            vra(i)  = vra(i) + vb + (1.0_wp - z)*(de_dz + dh_dz)
            vrb(i)  = vrb(i) + vb - (1.0_wp + z)*(de_dz + dh_dz)
            vs      = dh_dxt2 / r53
            vsaa(i) = vsaa(i) + vs
            vsab(i) = vsab(i) + 2.0_wp * vs
            vsbb(i) = vsbb(i) + vs
          end if
        end if
      else if (ra > DENS_TOL) then
        r13 = ra**(1.0_wp/3.0_wp); r53 = ra * r13 * r13; rs = RS_FACTOR / r13
        call pz81_eps_01(2, rs, e2, de2)
        if (saa(i) <= 1.0e-40_wp) then
          zk(i) = zk(i) + ra * e2
          if (ideriv > 0) vra(i) = vra(i) + e2 - (1.0_wp/3.0_wp)*rs*de2
        else
          xt2  = saa(i) / (ra * r53)
          numc = 0.002568_wp + 0.023266_wp*rs + 7.389e-6_wp*rs*rs
          denc = 1.0_wp + 8.723_wp*rs + 0.472_wp*rs*rs + 0.07389_wp*rs*rs*rs
          cp86 = 0.001667_wp + numc / denc
          x1sq = (RS_FACTOR * xt2) / rs
          mphi = C_MPHI * sqrt(x1sq) / cp86
          hp86 = x1sq * exp(-mphi) * cp86 / CBRT2
          zk(i) = zk(i) + ra * (e2 + hp86)
          if (ideriv > 0) then
            dnumc   = 0.023266_wp + 1.4778e-5_wp*rs
            ddenc   = 8.723_wp + 0.944_wp*rs + 0.22167_wp*rs*rs
            dcp86   = (dnumc*denc - numc*ddenc) / (denc * denc)
            dh_drs  = hp86 * ((1.0_wp + mphi)*dcp86/cp86 - (1.0_wp - 0.5_wp*mphi)/rs)
            dh_dxt2 = hp86 * (1.0_wp - 0.5_wp*mphi) / xt2
            vra(i)  = vra(i) + (e2 + hp86) - (1.0_wp/3.0_wp)*rs*(de2 + dh_drs) - (8.0_wp/3.0_wp)*xt2*dh_dxt2
            vsaa(i) = vsaa(i) + dh_dxt2 / r53
          end if
        end if
      else if (rb > DENS_TOL) then
        r13 = rb**(1.0_wp/3.0_wp); r53 = rb * r13 * r13; rs = RS_FACTOR / r13
        call pz81_eps_01(2, rs, e2, de2)
        if (sbb(i) <= 1.0e-40_wp) then
          zk(i) = zk(i) + rb * e2
          if (ideriv > 0) vrb(i) = vrb(i) + e2 - (1.0_wp/3.0_wp)*rs*de2
        else
          xt2  = sbb(i) / (rb * r53)
          numc = 0.002568_wp + 0.023266_wp*rs + 7.389e-6_wp*rs*rs
          denc = 1.0_wp + 8.723_wp*rs + 0.472_wp*rs*rs + 0.07389_wp*rs*rs*rs
          cp86 = 0.001667_wp + numc / denc
          x1sq = (RS_FACTOR * xt2) / rs
          mphi = C_MPHI * sqrt(x1sq) / cp86
          hp86 = x1sq * exp(-mphi) * cp86 / CBRT2
          zk(i) = zk(i) + rb * (e2 + hp86)
          if (ideriv > 0) then
            dnumc   = 0.023266_wp + 1.4778e-5_wp*rs
            ddenc   = 8.723_wp + 0.944_wp*rs + 0.22167_wp*rs*rs
            dcp86   = (dnumc*denc - numc*ddenc) / (denc * denc)
            dh_drs  = hp86 * ((1.0_wp + mphi)*dcp86/cp86 - (1.0_wp - 0.5_wp*mphi)/rs)
            dh_dxt2 = hp86 * (1.0_wp - 0.5_wp*mphi) / xt2
            vrb(i)  = vrb(i) + (e2 + hp86) - (1.0_wp/3.0_wp)*rs*(de2 + dh_drs) - (8.0_wp/3.0_wp)*xt2*dh_dxt2
            vsbb(i) = vsbb(i) + dh_dxt2 / r53
          end if
        end if
      end if
    end do
  end subroutine c_p86_uks_01

  !-----------------------------------------------------------------------------
  ! c_lyp_rks_01 / c_lyp_uks_01: Vectorized Lee-Yang-Parr GGA correlation
  !   (ideriv = 0, 1). Identically zero for fully spin-polarized single spin.
  !   Ref: Lee, Yang, Parr, PRB 37, 785 (1988); Miehlich et al., CPL 157, 200 (1989).
  !-----------------------------------------------------------------------------
  pure subroutine c_lyp_rks_01(ideriv, n, rho, sig, zk, vr, vs)
    integer,  intent(in)    :: ideriv, n
    real(wp), intent(in)    :: rho(n), sig(n)
    real(wp), intent(inout) :: zk(n), vr(n), vs(n)
    real(wp), parameter :: A_LYP  = 0.04918_wp, B_LYP = 0.132_wp, C_LYP = 0.2533_wp, D_LYP = 0.349_wp
    real(wp), parameter :: AB_LYP = A_LYP * B_LYP
    real(wp), parameter :: CF_LYP = 0.3_wp * (3.0_wp * PI * PI)**(2.0_wp/3.0_wp)
    real(wp) :: r, s, r13, r83, u, du, inv1pd, om, del, brk, dom_dr, ddel_dr, dinv_dr, dbrk_dr
    integer  :: i
    if (ideriv == 0) then
      do i = 1, n
        r = rho(i)
        if (r > DENS_TOL) then
          r13    = r**(1.0_wp/3.0_wp)
          r83    = (r * r) * (r13 * r13)
          u      = 1.0_wp / r13
          inv1pd = 1.0_wp / (1.0_wp + D_LYP * u)
          om     = exp(-C_LYP * u) * inv1pd / (r * r * r * r13 * r13)
          del    = C_LYP * u + D_LYP * u * inv1pd
          brk    = CF_LYP * r83 - ((3.0_wp + 7.0_wp*del) / 72.0_wp) * sig(i)
          zk(i)  = zk(i) - A_LYP * r * inv1pd - AB_LYP * om * r * r * brk
        end if
      end do
    else
      do i = 1, n
        r = rho(i); s = sig(i)
        if (r > DENS_TOL) then
          r13     = r**(1.0_wp/3.0_wp)
          r83     = (r * r) * (r13 * r13)
          u       = 1.0_wp / r13
          du      = D_LYP * u
          inv1pd  = 1.0_wp / (1.0_wp + du)
          om      = exp(-C_LYP * u) * inv1pd / (r * r * r * r13 * r13)
          del     = C_LYP * u + du * inv1pd
          brk     = CF_LYP * r83 - ((3.0_wp + 7.0_wp*del) / 72.0_wp) * s
          zk(i)   = zk(i) - A_LYP * r * inv1pd - AB_LYP * om * r * r * brk
          dinv_dr = du * inv1pd * inv1pd / (3.0_wp * r)
          dom_dr  = om * (del - 11.0_wp) / (3.0_wp * r)
          ddel_dr = -(del - (du * inv1pd)**2) / (3.0_wp * r)
          dbrk_dr = (8.0_wp/3.0_wp) * CF_LYP * (r83 / r) - (7.0_wp/72.0_wp) * ddel_dr * s
          vr(i)   = vr(i) - A_LYP * (inv1pd + r * dinv_dr) &
                          - AB_LYP * ((dom_dr * r * r + 2.0_wp * om * r) * brk + om * r * r * dbrk_dr)
          vs(i)   = vs(i) + AB_LYP * om * r * r * ((3.0_wp + 7.0_wp*del) / 72.0_wp)
        end if
      end do
    end if
  end subroutine c_lyp_rks_01

  pure subroutine c_lyp_uks_01(ideriv, n, rhoa, rhob, saa, sab, sbb, zk, vra, vrb, vsaa, vsab, vsbb)
    integer,  intent(in)    :: ideriv, n
    real(wp), intent(in)    :: rhoa(n), rhob(n), saa(n), sab(n), sbb(n)
    real(wp), intent(inout) :: zk(n), vra(n), vrb(n), vsaa(n), vsab(n), vsbb(n)
    real(wp), parameter :: A_LYP  = 0.04918_wp, B_LYP = 0.132_wp, C_LYP = 0.2533_wp, D_LYP = 0.349_wp
    real(wp), parameter :: AB_LYP = A_LYP * B_LYP
    real(wp), parameter :: CF2_11 = (2.0_wp**(11.0_wp/3.0_wp)) * 0.3_wp * (3.0_wp * PI * PI)**(2.0_wp/3.0_wp)
    real(wp) :: ra, rb, sa, sb, sxab, rho, invr, r13, u, du, inv1pd, om, del
    real(wp) :: ra83, rb83, rar, rbr, p1, caa, cbb, cab, a0, tot, tmp1
    real(wp) :: dinv_dr, dom_dr, ddel_dr, dtmp1_a, dtmp1_b
    real(wp) :: da0_a, da0_b, dcaa_a, dcaa_b, dcbb_a, dcbb_b, dcab_a, dcab_b, dtot_a, dtot_b
    integer  :: i
    do i = 1, n
      ra = rhoa(i); rb = rhob(i)
      if (ra > DENS_TOL .and. rb > DENS_TOL) then
        sa     = saa(i); sxab = sab(i); sb = sbb(i)
        rho    = ra + rb
        invr   = 1.0_wp / rho
        r13    = rho**(1.0_wp/3.0_wp)
        u      = 1.0_wp / r13
        du     = D_LYP * u
        inv1pd = 1.0_wp / (1.0_wp + du)
        om     = exp(-C_LYP * u) * inv1pd / (rho * rho * rho * r13 * r13)
        del    = C_LYP * u + du * inv1pd
        ra83   = ra**(8.0_wp/3.0_wp)
        rb83   = rb**(8.0_wp/3.0_wp)
        rar    = ra * invr
        rbr    = rb * invr
        p1     = (1.0_wp - 3.0_wp*del) / 9.0_wp
        a0     = CF2_11 * ra * rb * (ra83 + rb83)
        caa    = ra * rb * (p1 - ((del - 11.0_wp)/9.0_wp) * rar) - rb * rb
        cbb    = ra * rb * (p1 - ((del - 11.0_wp)/9.0_wp) * rbr) - ra * ra
        cab    = 2.0_wp * ra * rb * ((47.0_wp - 7.0_wp*del)/18.0_wp) - (4.0_wp/3.0_wp) * rho * rho
        tot    = a0 + caa*sa + cab*sxab + cbb*sb
        tmp1   = -4.0_wp * A_LYP * ra * rb * invr * inv1pd
        zk(i)  = zk(i) + tmp1 - AB_LYP * om * tot
        if (ideriv > 0) then
          dinv_dr = du * inv1pd * inv1pd * invr / 3.0_wp
          dom_dr  = om * (del - 11.0_wp) * invr / 3.0_wp
          ddel_dr = -(del - (du * inv1pd)**2) * invr / 3.0_wp

          dtmp1_a = -4.0_wp * A_LYP * (rb*rb*invr*invr*inv1pd + ra*rb*invr*dinv_dr)
          dtmp1_b = -4.0_wp * A_LYP * (ra*ra*invr*invr*inv1pd + ra*rb*invr*dinv_dr)

          da0_a   = CF2_11 * rb * ((11.0_wp/3.0_wp)*ra83 + rb83)
          da0_b   = CF2_11 * ra * (ra83 + (11.0_wp/3.0_wp)*rb83)

          dcaa_a  = rb*(p1 - ((del - 11.0_wp)/9.0_wp)*rar) &
                  + ra*rb*((-1.0_wp/3.0_wp - rar/9.0_wp)*ddel_dr - ((del - 11.0_wp)/9.0_wp)*(rb*invr*invr))
          dcaa_b  = ra*(p1 - ((del - 11.0_wp)/9.0_wp)*rar) &
                  + ra*rb*((-1.0_wp/3.0_wp - rar/9.0_wp)*ddel_dr + ((del - 11.0_wp)/9.0_wp)*(ra*invr*invr)) - 2.0_wp*rb

          dcbb_a  = rb*(p1 - ((del - 11.0_wp)/9.0_wp)*rbr) &
                  + ra*rb*((-1.0_wp/3.0_wp - rbr/9.0_wp)*ddel_dr + ((del - 11.0_wp)/9.0_wp)*(rb*invr*invr)) - 2.0_wp*ra
          dcbb_b  = ra*(p1 - ((del - 11.0_wp)/9.0_wp)*rbr) &
                  + ra*rb*((-1.0_wp/3.0_wp - rbr/9.0_wp)*ddel_dr - ((del - 11.0_wp)/9.0_wp)*(ra*invr*invr))

          dcab_a  = 2.0_wp*rb*((47.0_wp - 7.0_wp*del)/18.0_wp) - (7.0_wp/9.0_wp)*ra*rb*ddel_dr - (8.0_wp/3.0_wp)*rho
          dcab_b  = 2.0_wp*ra*((47.0_wp - 7.0_wp*del)/18.0_wp) - (7.0_wp/9.0_wp)*ra*rb*ddel_dr - (8.0_wp/3.0_wp)*rho

          dtot_a  = da0_a + dcaa_a*sa + dcab_a*sxab + dcbb_a*sb
          dtot_b  = da0_b + dcaa_b*sa + dcab_b*sxab + dcbb_b*sb

          vra(i)  = vra(i) + dtmp1_a - AB_LYP * (dom_dr * tot + om * dtot_a)
          vrb(i)  = vrb(i) + dtmp1_b - AB_LYP * (dom_dr * tot + om * dtot_b)
          vsaa(i) = vsaa(i) - AB_LYP * om * caa
          vsab(i) = vsab(i) - AB_LYP * om * cab
          vsbb(i) = vsbb(i) - AB_LYP * om * cbb
        end if
      end if
    end do
  end subroutine c_lyp_uks_01

  !-----------------------------------------------------------------------------
  ! pw91_c_core_01: Core PW91 GGA correlation ec(rs, z, xt2) and exact 1st
  !   derivatives w.r.t. (rs, z, xt2) (both constant-z and general z).
  !   Ref: Perdew et al., Phys. Rev. B 46, 6671 (1992).
  !-----------------------------------------------------------------------------
  pure subroutine pw91_c_core_01(is_constz, ipol, rs, z, xt2, ec_tot, dec_drs, dec_dz, dec_dxt2)
    logical,  intent(in)  :: is_constz
    integer,  intent(in)  :: ipol
    real(wp), intent(in)  :: rs, z, xt2
    real(wp), intent(out) :: ec_tot, dec_drs, dec_dz, dec_dxt2
    real(wp), parameter :: NU_PW   = (16.0_wp / PI) * (3.0_wp * PI * PI)**(1.0_wp/3.0_wp)
    real(wp), parameter :: BETA_PW = NU_PW * 0.004235_wp
    real(wp), parameter :: C1_PW   = BETA_PW * BETA_PW / 0.18_wp
    real(wp), parameter :: C2_PW   = 0.18_wp / BETA_PW
    real(wp), parameter :: C_SHIFT = -2.568e-3_wp + 3.0_wp * 0.001667_wp / 7.0_wp
    real(wp), parameter :: HA1_PW  = -100.0_wp * (4.0_wp / PI) * (4.0_wp / (9.0_wp * PI))**(1.0_wp/3.0_wp)
    real(wp) :: phi, dphi, phi2, phi3, phi4, dphi3, inv_den_t, t2, dt2_drs, dt2_dz, dt2_dxt2
    real(wp) :: ec_lda, de_drs, de_dz, cp3, u, du_drs, du_dz
    real(wp) :: exu, epu, emu, av, dav_drs, dav_dz, y, dy_drs, dy_dz, dy_dxt2
    real(wp) :: q, w, ltot, dl_du, dl_dy, h0, dh0_drs, dh0_dz, dh0_dxt2
    real(wp) :: numc, denc, dnumc, ddenc, cxc, dcxc, pref, exph, eh, h1, dh1_drs, dh1_dz, dh1_dxt2

    if (is_constz) then
      if (ipol == 0) then; phi = 1.0_wp; else; phi = 1.0_wp / CBRT2; end if
      dphi = 0.0_wp
      call pw92_g_01(0, ipol + 1, rs, ec_lda, de_drs)
      de_dz = 0.0_wp
    else
      call mphi_01(z, phi, dphi)
      call pw92_eps_01(0, rs, z, ec_lda, de_drs, de_dz)
    end if

    phi2      = phi * phi
    phi3      = phi2 * phi
    phi4      = phi3 * phi
    dphi3     = 3.0_wp * phi2 * dphi
    inv_den_t = 1.0_wp / (16.0_wp * CBRT2_2 * phi2 * rs)
    t2        = xt2 * inv_den_t
    dt2_drs   = -t2 / rs
    dt2_dz    = -2.0_wp * t2 * dphi / phi
    dt2_dxt2  = inv_den_t

    cp3    = C1_PW * phi3
    u      = -ec_lda / cp3
    du_drs = -de_drs / cp3
    du_dz  = (-de_dz - u * C1_PW * dphi3) / cp3

    if (u > 500.0_wp) then
      ltot     = sc_log1p(C2_PW * t2)
      h0       = ec_lda + cp3 * ltot
      dh0_drs  = de_drs + cp3 * C2_PW * dt2_drs / (1.0_wp + C2_PW * t2)
      dh0_dz   = de_dz  + C1_PW * dphi3 * ltot + cp3 * C2_PW * dt2_dz / (1.0_wp + C2_PW * t2)
      dh0_dxt2 = cp3 * C2_PW * dt2_dxt2 / (1.0_wp + C2_PW * t2)
    else
      exu     = sc_expm1(u)
      epu     = exp(u)
      av      = C2_PW / exu
      dav_drs = (-av * epu * du_drs) / exu
      dav_dz  = (-av * epu * du_dz)  / exu
      y       = av * t2
      if (y > 1.0e100_wp) then
        h0 = 0.0_wp; dh0_drs = 0.0_wp; dh0_dz = 0.0_wp; dh0_dxt2 = 0.0_wp
      else
        dy_drs   = dav_drs * t2 + av * dt2_drs
        dy_dz    = dav_dz  * t2 + av * dt2_dz
        dy_dxt2  = av * dt2_dxt2
        q        = 1.0_wp + y + y * y
        emu      = exp(-u)
        w        = sc_expm1(-u) / q
        ltot     = sc_log1p(w)
        h0       = cp3 * ltot
        dl_du    = -emu / (q * (1.0_wp + w))
        dl_dy    = -w * (1.0_wp + 2.0_wp*y) / (q * (1.0_wp + w))
        dh0_drs  = cp3 * (dl_du * du_drs + dl_dy * dy_drs)
        dh0_dz   = C1_PW * dphi3 * ltot + cp3 * (dl_du * du_dz + dl_dy * dy_dz)
        dh0_dxt2 = cp3 * dl_dy * dy_dxt2
      end if
    end if

    numc  = 2.568_wp + 23.266_wp*rs + 0.007389_wp*rs*rs
    denc  = 1000.0_wp * (1.0_wp + 8.723_wp*rs + 0.472_wp*rs*rs + 0.07389_wp*rs*rs*rs)
    dnumc = 23.266_wp + 0.014778_wp*rs
    ddenc = 1000.0_wp * (8.723_wp + 0.944_wp*rs + 0.22167_wp*rs*rs)
    cxc   = numc / denc
    dcxc  = (dnumc*denc - numc*ddenc) / (denc * denc)
    pref  = NU_PW * (cxc + C_SHIFT) * phi3
    eh    = HA1_PW * rs * phi4 * t2
    exph  = exp(eh)
    h1    = pref * t2 * exph

    dh1_drs  = NU_PW * dcxc * phi3 * t2 * exph + pref * exph * (dt2_drs * (1.0_wp + eh) + t2 * HA1_PW * phi4 * t2)
    dh1_dz   = NU_PW * (cxc + C_SHIFT) * exph * (dphi3 * t2 + phi3 * (dt2_dz * (1.0_wp + eh) + t2 * 4.0_wp * eh * dphi / phi))
    dh1_dxt2 = pref * exph * dt2_dxt2 * (1.0_wp + eh)

    ec_tot   = h0 + h1
    dec_drs  = dh0_drs  + dh1_drs
    dec_dz   = dh0_dz   + dh1_dz
    dec_dxt2 = dh0_dxt2 + dh1_dxt2
  end subroutine pw91_c_core_01

  !-----------------------------------------------------------------------------
  ! c_pw91_rks_01 / c_pw91_uks_01: Vectorized PW91 GGA correlation (ideriv=0,1).
  !-----------------------------------------------------------------------------
  pure subroutine c_pw91_rks_01(ideriv, n, rho, sig, zk, vr, vs)
    integer,  intent(in)    :: ideriv, n
    real(wp), intent(in)    :: rho(n), sig(n)
    real(wp), intent(inout) :: zk(n), vr(n), vs(n)
    real(wp) :: r, r13, r53, rs, xt2, ec, de_drs, de_dz, de_dxt2
    integer  :: i
    do i = 1, n
      r = rho(i)
      if (r > DENS_TOL) then
        r13 = r**(1.0_wp/3.0_wp); r53 = r * r13 * r13
        rs  = RS_FACTOR / r13
        xt2 = sig(i) / (r * r53)
        call pw91_c_core_01(.true., 0, rs, 0.0_wp, xt2, ec, de_drs, de_dz, de_dxt2)
        zk(i) = zk(i) + r * ec
        if (ideriv > 0) then
          vr(i) = vr(i) + ec - (1.0_wp/3.0_wp)*rs*de_drs - (8.0_wp/3.0_wp)*xt2*de_dxt2
          vs(i) = vs(i) + de_dxt2 / r53
        end if
      end if
    end do
  end subroutine c_pw91_rks_01

  pure subroutine c_pw91_uks_01(ideriv, n, rhoa, rhob, saa, sab, sbb, zk, vra, vrb, vsaa, vsab, vsbb)
    integer,  intent(in)    :: ideriv, n
    real(wp), intent(in)    :: rhoa(n), rhob(n), saa(n), sab(n), sbb(n)
    real(wp), intent(inout) :: zk(n), vra(n), vrb(n), vsaa(n), vsab(n), vsbb(n)
    real(wp) :: ra, rb, rho, z, r13, r53, rs, stot, xt2, ec, de_drs, de_dz, de_dxt2, vb, vs
    integer  :: i
    do i = 1, n
      ra = rhoa(i); rb = rhob(i)
      if (ra > DENS_TOL .and. rb > DENS_TOL) then
        rho  = ra + rb; z = (ra - rb) / rho
        r13  = rho**(1.0_wp/3.0_wp); r53 = rho * r13 * r13; rs = RS_FACTOR / r13
        stot = max(saa(i) + 2.0_wp*sab(i) + sbb(i), 0.0_wp)
        xt2  = stot / (rho * r53)
        call pw91_c_core_01(.false., 0, rs, z, xt2, ec, de_drs, de_dz, de_dxt2)
        zk(i) = zk(i) + rho * ec
        if (ideriv > 0) then
          vb      = ec - (1.0_wp/3.0_wp)*rs*de_drs - (8.0_wp/3.0_wp)*xt2*de_dxt2
          vra(i)  = vra(i) + vb + (1.0_wp - z)*de_dz
          vrb(i)  = vrb(i) + vb - (1.0_wp + z)*de_dz
          vs      = de_dxt2 / r53
          vsaa(i) = vsaa(i) + vs
          vsab(i) = vsab(i) + 2.0_wp * vs
          vsbb(i) = vsbb(i) + vs
        end if
      else if (ra > DENS_TOL) then
        r13 = ra**(1.0_wp/3.0_wp); r53 = ra * r13 * r13; rs = RS_FACTOR / r13
        xt2 = saa(i) / (ra * r53)
        call pw91_c_core_01(.true., 1, rs, 1.0_wp, xt2, ec, de_drs, de_dz, de_dxt2)
        zk(i) = zk(i) + ra * ec
        if (ideriv > 0) then
          vra(i)  = vra(i) + ec - (1.0_wp/3.0_wp)*rs*de_drs - (8.0_wp/3.0_wp)*xt2*de_dxt2
          vsaa(i) = vsaa(i) + de_dxt2 / r53
        end if
      else if (rb > DENS_TOL) then
        r13 = rb**(1.0_wp/3.0_wp); r53 = rb * r13 * r13; rs = RS_FACTOR / r13
        xt2 = sbb(i) / (rb * r53)
        call pw91_c_core_01(.true., 1, rs, 1.0_wp, xt2, ec, de_drs, de_dz, de_dxt2)
        zk(i) = zk(i) + rb * ec
        if (ideriv > 0) then
          vrb(i)  = vrb(i) + ec - (1.0_wp/3.0_wp)*rs*de_drs - (8.0_wp/3.0_wp)*xt2*de_dxt2
          vsbb(i) = vsbb(i) + de_dxt2 / r53
        end if
      end if
    end do
  end subroutine c_pw91_uks_01

  !-----------------------------------------------------------------------------
  ! c_pbe_rks_01 / c_pbe_uks_01: Vectorized PBE GGA correlation (ideriv = 0, 1).
  !   Ref: Perdew, Burke, Ernzerhof, PRL 77, 3865 (1996).
  !-----------------------------------------------------------------------------
  pure subroutine c_pbe_rks_01(ideriv, n, rho, sig, zk, vr, vs)
    integer,  intent(in)    :: ideriv, n
    real(wp), intent(in)    :: rho(n), sig(n)
    real(wp), intent(inout) :: zk(n), vr(n), vs(n)
    real(wp) :: r, r13, r53, rs, xt2, ec, de_drs, de_dz, de_dxt2, eh, dh1, dh2, dh3
    integer  :: i
    do i = 1, n
      r = rho(i)
      if (r > DENS_TOL) then
        r13 = r**(1.0_wp/3.0_wp); r53 = r * r13 * r13
        rs  = RS_FACTOR / r13
        xt2 = sig(i) / (r * r53)
        call pbe_c_core_01(ideriv, 0, .true., 0, .false., rs, 0.0_wp, xt2, ec, de_drs, de_dz, de_dxt2, eh, dh1, dh2, dh3)
        zk(i) = zk(i) + r * ec
        if (ideriv > 0) then
          vr(i) = vr(i) + ec - (1.0_wp/3.0_wp)*rs*de_drs - (8.0_wp/3.0_wp)*xt2*de_dxt2
          vs(i) = vs(i) + de_dxt2 / r53
        end if
      end if
    end do
  end subroutine c_pbe_rks_01

  pure subroutine c_pbe_uks_01(ideriv, n, rhoa, rhob, saa, sab, sbb, zk, vra, vrb, vsaa, vsab, vsbb)
    integer,  intent(in)    :: ideriv, n
    real(wp), intent(in)    :: rhoa(n), rhob(n), saa(n), sab(n), sbb(n)
    real(wp), intent(inout) :: zk(n), vra(n), vrb(n), vsaa(n), vsab(n), vsbb(n)
    real(wp) :: ra, rb, rho, z, r13, r53, rs, stot, xt2, ec, de_drs, de_dz, de_dxt2, eh, dh1, dh2, dh3, vb, vs
    integer  :: i
    do i = 1, n
      ra = rhoa(i); rb = rhob(i)
      if (ra > DENS_TOL .and. rb > DENS_TOL) then
        rho  = ra + rb; z = (ra - rb) / rho
        r13  = rho**(1.0_wp/3.0_wp); r53 = rho * r13 * r13; rs = RS_FACTOR / r13
        stot = max(saa(i) + 2.0_wp*sab(i) + sbb(i), 0.0_wp)
        xt2  = stot / (rho * r53)
        call pbe_c_core_01(ideriv, 0, .false., 0, .false., rs, z, xt2, ec, de_drs, de_dz, de_dxt2, eh, dh1, dh2, dh3)
        zk(i) = zk(i) + rho * ec
        if (ideriv > 0) then
          vb      = ec - (1.0_wp/3.0_wp)*rs*de_drs - (8.0_wp/3.0_wp)*xt2*de_dxt2
          vra(i)  = vra(i) + vb + (1.0_wp - z)*de_dz
          vrb(i)  = vrb(i) + vb - (1.0_wp + z)*de_dz
          vs      = de_dxt2 / r53
          vsaa(i) = vsaa(i) + vs
          vsab(i) = vsab(i) + 2.0_wp * vs
          vsbb(i) = vsbb(i) + vs
        end if
      else if (ra > DENS_TOL) then
        r13 = ra**(1.0_wp/3.0_wp); r53 = ra * r13 * r13; rs = RS_FACTOR / r13
        xt2 = saa(i) / (ra * r53)
        call pbe_c_core_01(ideriv, 0, .true., 1, .false., rs, 1.0_wp, xt2, ec, de_drs, de_dz, de_dxt2, eh, dh1, dh2, dh3)
        zk(i) = zk(i) + ra * ec
        if (ideriv > 0) then
          vra(i)  = vra(i) + ec - (1.0_wp/3.0_wp)*rs*de_drs - (8.0_wp/3.0_wp)*xt2*de_dxt2
          vsaa(i) = vsaa(i) + de_dxt2 / r53
        end if
      else if (rb > DENS_TOL) then
        r13 = rb**(1.0_wp/3.0_wp); r53 = rb * r13 * r13; rs = RS_FACTOR / r13
        xt2 = sbb(i) / (rb * r53)
        call pbe_c_core_01(ideriv, 0, .true., 1, .false., rs, 1.0_wp, xt2, ec, de_drs, de_dz, de_dxt2, eh, dh1, dh2, dh3)
        zk(i) = zk(i) + rb * ec
        if (ideriv > 0) then
          vrb(i)  = vrb(i) + ec - (1.0_wp/3.0_wp)*rs*de_drs - (8.0_wp/3.0_wp)*xt2*de_dxt2
          vsbb(i) = vsbb(i) + de_dxt2 / r53
        end if
      end if
    end do
  end subroutine c_pbe_uks_01

  !-----------------------------------------------------------------------------
  ! c_tpss_rks_01 / c_tpss_uks_01: Vectorized TPSS (irev=0) and revTPSS (irev=1)
  !   meta-GGA correlation using reverse-mode 1st derivatives (ideriv = 0, 1).
  !   Refs: Tao et al., PRL 91, 146401 (2003); Perdew et al., PRL 103, 026403 (2009).
  !-----------------------------------------------------------------------------
  pure subroutine c_tpss_rks_01(ideriv, irev, n, rho, sig, tau, zk, vr, vs, vt)
    integer,  intent(in)    :: ideriv, irev, n
    real(wp), intent(in)    :: rho(n), sig(n), tau(n)
    real(wp), intent(inout) :: zk(n), vr(n), vs(n), vt(n)
    real(wp), parameter :: XS2_FAC = 0.25_wp * (2.0_wp**(8.0_wp/3.0_wp))
    real(wp) :: c0_val, r, s, tt, r13, r53, rs, xt2
    real(wp) :: ec, de_drs, de_dz, de_dxt2, eh, dh1, dh2, dh3
    real(wp) :: rs_s, xs2, es, des_drs, des_dz, des_dxs2
    real(wp) :: aux, aux2, aux3, par_def, f0, ec_final
    real(wp) :: df0_bar, daux_bar, dec_bar, des_bar, drs_bar, dxt2_bar
    integer  :: i

    if (irev == 0) then; c0_val = TPSS_C_C0(1); else; c0_val = REVTPSS_C_C0(1); end if

    do i = 1, n
      r = rho(i)
      if (r > MGGA_TOL) then
        s   = sig(i)
        tt  = max(tau(i), TAU_FLOOR)
        r13 = r**(1.0_wp/3.0_wp); r53 = r * r13 * r13
        rs  = RS_FACTOR / r13
        xt2 = s / (r * r53)
        call pbe_c_core_01(ideriv, irev, .true., 0, .false., rs, 0.0_wp, xt2, ec, de_drs, de_dz, de_dxt2, eh, dh1, dh2, dh3)
        aux = s / (8.0_wp * r * tt)
        if (aux >= 1.0_wp) aux = 1.0_wp
        aux2 = aux * aux
        aux3 = aux2 * aux

        rs_s = CBRT2 * rs
        xs2  = XS2_FAC * xt2
        call pbe_c_core_01(ideriv, irev, .true., 1, .false., rs_s, 1.0_wp, xs2, es, des_drs, des_dz, des_dxs2, eh, dh1, dh2, dh3)
        if (ec < es) then
          par_def = ec - es
        else
          par_def = 0.0_wp
        end if
        f0       = ec * (1.0_wp - aux2) + (1.0_wp + c0_val) * aux2 * par_def
        ec_final = f0 * (1.0_wp + TPSS_C_D * f0 * aux3)
        zk(i)    = zk(i) + r * ec_final

        if (ideriv > 0) then
          df0_bar  = r * (1.0_wp + 2.0_wp * TPSS_C_D * f0 * aux3)
          daux_bar = r * (3.0_wp * TPSS_C_D * f0 * f0 * aux2) &
                   + df0_bar * (2.0_wp * aux * ((1.0_wp + c0_val)*par_def - ec))
          dec_bar  = df0_bar * (1.0_wp - aux2)
          des_bar  = 0.0_wp
          if (ec < es) then
            dec_bar = dec_bar + df0_bar * (1.0_wp + c0_val) * aux2
            des_bar = -df0_bar * (1.0_wp + c0_val) * aux2
          end if
          drs_bar  = dec_bar * de_drs  + des_bar * des_drs * CBRT2
          dxt2_bar = dec_bar * de_dxt2 + des_bar * des_dxs2 * XS2_FAC
          vr(i)    = vr(i) + ec_final - (1.0_wp/3.0_wp)*(rs/r)*drs_bar - (8.0_wp/3.0_wp)*(xt2/r)*dxt2_bar
          vs(i)    = vs(i) + dxt2_bar / (r * r53)
          if (s < 8.0_wp * r * tt) then
            vr(i) = vr(i) - daux_bar * (aux / r)
            vs(i) = vs(i) + daux_bar / (8.0_wp * r * tt)
            vt(i) = vt(i) - daux_bar * (aux / tt)
          end if
        end if
      end if
    end do
  end subroutine c_tpss_rks_01

  pure subroutine c_tpss_uks_01(ideriv, irev, n, rhoa, rhob, saa, sab, sbb, taua, taub, &
      zk, vra, vrb, vsaa, vsab, vsbb, vta, vtb)
    integer,  intent(in)    :: ideriv, irev, n
    real(wp), intent(in)    :: rhoa(n), rhob(n), saa(n), sab(n), sbb(n), taua(n), taub(n)
    real(wp), intent(inout) :: zk(n), vra(n), vrb(n), vsaa(n), vsab(n), vsbb(n), vta(n), vtb(n)
    real(wp), parameter :: XI_DEN_C = (3.0_wp * PI * PI)**(2.0_wp/3.0_wp)
    real(wp) :: c0v(4), c0_pol, ra, rb, sa, sxab, sb, rho, z, z2, r13, r53, rs, stot, xt2, tt
    real(wp) :: ec, de_drs, de_dz, de_dxt2, eh, dh1, dh2, dh3
    real(wp) :: aux, aux2, aux3, c00, dc00_dz, nxi, dxi, xi2, opz, omz, sz, dsz_dz, bxi, c0
    real(wp) :: rsa, rsb, ra53, rb53, xa2, xb2, ea, dea_drs, dea_dz, dea_dxa2, eb, deb_drs, deb_dz, deb_dxb2
    real(wp) :: par_def, f0, ec_final, df0_bar, daux_bar, dc0_bar, dec_bar, dpar_bar, dea_bar, deb_bar
    real(wp) :: drs_bar, dz_bar, dxt2_bar, dxi2_bar, vb, vs, dt_bar, dc0_dxi2, dc0_dz, tmp_s
    integer  :: i

    if (irev == 0) then; c0v = TPSS_C_C0; else; c0v = REVTPSS_C_C0; end if
    c0_pol = sum(c0v)

    do i = 1, n
      ra = rhoa(i); rb = rhob(i)
      if (ra > MGGA_TOL .and. rb > MGGA_TOL) then
        sa   = saa(i); sxab = sab(i); sb = sbb(i)
        rho  = ra + rb; z = (ra - rb) / rho; z2 = z * z
        r13  = rho**(1.0_wp/3.0_wp); r53 = rho * r13 * r13; rs = RS_FACTOR / r13
        stot = max(sa + 2.0_wp*sxab + sb, 0.0_wp)
        xt2  = stot / (rho * r53)
        call pbe_c_core_01(ideriv, irev, .false., 0, .false., rs, z, xt2, ec, de_drs, de_dz, de_dxt2, eh, dh1, dh2, dh3)
        tt   = max(taua(i) + taub(i), TAU_FLOOR)
        aux  = stot / (8.0_wp * rho * tt)
        if (aux >= 1.0_wp) aux = 1.0_wp
        aux2 = aux * aux; aux3 = aux2 * aux

        c00 = c0v(1) + z2*(c0v(2) + z2*(c0v(3) + z2*c0v(4)))
        nxi = rb*rb*sa - 2.0_wp*ra*rb*sxab + ra*ra*sb
        dxi = XI_DEN_C * (rho**4) * (r13 * r13)
        xi2 = max(nxi, 0.0_wp) / dxi
        opz = 2.0_wp * ra / rho
        omz = 2.0_wp * rb / rho
        sz  = opz**(-4.0_wp/3.0_wp) + omz**(-4.0_wp/3.0_wp)
        bxi = 1.0_wp + 0.5_wp * xi2 * sz
        c0  = c00 / (bxi**4)

        ra53 = ra * (ra**(2.0_wp/3.0_wp))
        rb53 = rb * (rb**(2.0_wp/3.0_wp))
        rsa  = RS_FACTOR * (ra**(-1.0_wp/3.0_wp))
        rsb  = RS_FACTOR * (rb**(-1.0_wp/3.0_wp))
        xa2  = sa / (ra * ra53)
        xb2  = sb / (rb * rb53)
        call pbe_c_core_01(ideriv, irev, .true., 1, .false., rsa, 1.0_wp, xa2, ea, dea_drs, dea_dz, dea_dxa2, eh, dh1, dh2, dh3)
        call pbe_c_core_01(ideriv, irev, .true., 1, .false., rsb, 1.0_wp, xb2, eb, deb_drs, deb_dz, deb_dxb2, eh, dh1, dh2, dh3)

        par_def = 0.0_wp
        if (ec < ea) par_def = par_def + (ra/rho) * (ec - ea)
        if (ec < eb) par_def = par_def + (rb/rho) * (ec - eb)
        f0       = ec*(1.0_wp - aux2) + (1.0_wp + c0)*aux2*par_def
        ec_final = f0 * (1.0_wp + TPSS_C_D * f0 * aux3)
        zk(i)    = zk(i) + rho * ec_final

        if (ideriv > 0) then
          df0_bar  = rho * (1.0_wp + 2.0_wp * TPSS_C_D * f0 * aux3)
          daux_bar = rho * (3.0_wp * TPSS_C_D * f0 * f0 * aux2) &
                   + df0_bar * (2.0_wp * aux * ((1.0_wp + c0)*par_def - ec))
          dc0_bar  = df0_bar * aux2 * par_def
          dpar_bar = df0_bar * (1.0_wp + c0) * aux2
          dec_bar  = df0_bar * (1.0_wp - aux2)
          dea_bar  = 0.0_wp; deb_bar = 0.0_wp

          ! Contributions from par_def = (ra/rho)*(ec-ea)*[ec<ea] + (rb/rho)*(ec-eb)*[ec<eb]
          if (ec < ea) then
            dec_bar = dec_bar + dpar_bar * (ra / rho)
            dea_bar = -dpar_bar * (ra / rho)
            vra(i)  = vra(i) + dpar_bar * (ec - ea) * (rb / (rho * rho))
            vrb(i)  = vrb(i) - dpar_bar * (ec - ea) * (ra / (rho * rho))
          end if
          if (ec < eb) then
            dec_bar = dec_bar + dpar_bar * (rb / rho)
            deb_bar = -dpar_bar * (rb / rho)
            vra(i)  = vra(i) - dpar_bar * (ec - eb) * (rb / (rho * rho))
            vrb(i)  = vrb(i) + dpar_bar * (ec - eb) * (ra / (rho * rho))
          end if

          ! Contributions from c0(z, xi2)
          dc00_dz  = z * (2.0_wp*c0v(2) + z2*(4.0_wp*c0v(3) + 6.0_wp*z2*c0v(4)))
          dsz_dz   = (-4.0_wp/3.0_wp) * (opz**(-7.0_wp/3.0_wp) - omz**(-7.0_wp/3.0_wp))
          dc0_dz   = dc00_dz / (bxi**4) - 2.0_wp * c0 * xi2 * dsz_dz / bxi
          dc0_dxi2 = -2.0_wp * c0 * sz / bxi
          dxi2_bar = dc0_bar * dc0_dxi2

          ! Contributions from ec_tot(rs, z, xt2) and c0(z)
          drs_bar  = dec_bar * de_drs
          dz_bar   = dec_bar * de_dz + dc0_bar * dc0_dz
          dxt2_bar = dec_bar * de_dxt2

          vb      = ec_final - (1.0_wp/3.0_wp)*(rs/rho)*drs_bar - (8.0_wp/3.0_wp)*(xt2/rho)*dxt2_bar
          vra(i)  = vra(i) + vb + ((1.0_wp - z)/rho)*dz_bar
          vrb(i)  = vrb(i) + vb - ((1.0_wp + z)/rho)*dz_bar
          vs      = dxt2_bar / (rho * r53)
          vsaa(i) = vsaa(i) + vs
          vsab(i) = vsab(i) + 2.0_wp * vs
          vsbb(i) = vsbb(i) + vs

          ! Contributions from xi2(ra, rb, sa, sab, sb)
          ! Note: always propagate gradient of nxi = |rb*ga - ra*gb|^2 (even at nxi=0)
          vra(i)  = vra(i)  + dxi2_bar * ((-2.0_wp*rb*sxab + 2.0_wp*ra*sb)/dxi - (14.0_wp/3.0_wp)*xi2/rho)
          vrb(i)  = vrb(i)  + dxi2_bar * (( 2.0_wp*rb*sa   - 2.0_wp*ra*sxab)/dxi - (14.0_wp/3.0_wp)*xi2/rho)
          vsaa(i) = vsaa(i) + dxi2_bar * (rb * rb / dxi)
          vsab(i) = vsab(i) + dxi2_bar * (-2.0_wp * ra * rb / dxi)
          vsbb(i) = vsbb(i) + dxi2_bar * (ra * ra / dxi)

          ! Contributions from ea(rsa, xa2) and eb(rsb, xb2)
          if (dea_bar /= 0.0_wp) then
            vra(i)  = vra(i)  + dea_bar * (-(1.0_wp/3.0_wp)*(rsa/ra)*dea_drs - (8.0_wp/3.0_wp)*(xa2/ra)*dea_dxa2)
            vsaa(i) = vsaa(i) + dea_bar * (dea_dxa2 / (ra * ra53))
          end if
          if (deb_bar /= 0.0_wp) then
            vrb(i)  = vrb(i)  + deb_bar * (-(1.0_wp/3.0_wp)*(rsb/rb)*deb_drs - (8.0_wp/3.0_wp)*(xb2/rb)*deb_dxb2)
            vsbb(i) = vsbb(i) + deb_bar * (deb_dxb2 / (rb * rb53))
          end if

          ! Contributions from aux = stot / (8*rho*tautot) when unclamped
          if (stot < 8.0_wp * rho * tt) then
            tmp_s   = daux_bar / (8.0_wp * rho * tt)
            vra(i)  = vra(i)  - daux_bar * (aux / rho)
            vrb(i)  = vrb(i)  - daux_bar * (aux / rho)
            vsaa(i) = vsaa(i) + tmp_s
            vsab(i) = vsab(i) + 2.0_wp * tmp_s
            vsbb(i) = vsbb(i) + tmp_s
            if (taua(i) + taub(i) >= TAU_FLOOR) then
              dt_bar = -daux_bar * (aux / tt)
              vta(i) = vta(i) + dt_bar
              vtb(i) = vtb(i) + dt_bar
            end if
          end if
        end if
      else if (ra > MGGA_TOL) then
        r13 = ra**(1.0_wp/3.0_wp); r53 = ra * r13 * r13; rs = RS_FACTOR / r13
        sa  = saa(i); xt2 = sa / (ra * r53); tt = max(taua(i), TAU_FLOOR)
        call pbe_c_core_01(ideriv, irev, .true., 1, .false., rs, 1.0_wp, xt2, ec, de_drs, de_dz, de_dxt2, eh, dh1, dh2, dh3)
        aux = sa / (8.0_wp * ra * tt); if (aux >= 1.0_wp) aux = 1.0_wp
        aux2 = aux * aux; aux3 = aux2 * aux
        f0 = ec * (1.0_wp - aux2)
        ec_final = f0 * (1.0_wp + TPSS_C_D * f0 * aux3)
        zk(i) = zk(i) + ra * ec_final
        if (ideriv > 0) then
          df0_bar  = ra * (1.0_wp + 2.0_wp * TPSS_C_D * f0 * aux3)
          daux_bar = ra * (3.0_wp * TPSS_C_D * f0 * f0 * aux2) - df0_bar * 2.0_wp * aux * ec
          dec_bar  = df0_bar * (1.0_wp - aux2)
          vra(i)   = vra(i) + ec_final - (1.0_wp/3.0_wp)*(rs/ra)*dec_bar*de_drs - (8.0_wp/3.0_wp)*(xt2/ra)*dec_bar*de_dxt2
          vsaa(i)  = vsaa(i) + dec_bar * de_dxt2 / (ra * r53)
          if (sa < 8.0_wp * ra * tt) then
            vra(i)  = vra(i)  - daux_bar * (aux / ra)
            vsaa(i) = vsaa(i) + daux_bar / (8.0_wp * ra * tt)
            vta(i)  = vta(i)  - daux_bar * (aux / tt)
          end if
        end if
      else if (rb > MGGA_TOL) then
        r13 = rb**(1.0_wp/3.0_wp); r53 = rb * r13 * r13; rs = RS_FACTOR / r13
        sb  = sbb(i); xt2 = sb / (rb * r53); tt = max(taub(i), TAU_FLOOR)
        call pbe_c_core_01(ideriv, irev, .true., 1, .false., rs, 1.0_wp, xt2, ec, de_drs, de_dz, de_dxt2, eh, dh1, dh2, dh3)
        aux = sb / (8.0_wp * rb * tt); if (aux >= 1.0_wp) aux = 1.0_wp
        aux2 = aux * aux; aux3 = aux2 * aux
        f0 = ec * (1.0_wp - aux2)
        ec_final = f0 * (1.0_wp + TPSS_C_D * f0 * aux3)
        zk(i) = zk(i) + rb * ec_final
        if (ideriv > 0) then
          df0_bar  = rb * (1.0_wp + 2.0_wp * TPSS_C_D * f0 * aux3)
          daux_bar = rb * (3.0_wp * TPSS_C_D * f0 * f0 * aux2) - df0_bar * 2.0_wp * aux * ec
          dec_bar  = df0_bar * (1.0_wp - aux2)
          vrb(i)   = vrb(i) + ec_final - (1.0_wp/3.0_wp)*(rs/rb)*dec_bar*de_drs - (8.0_wp/3.0_wp)*(xt2/rb)*dec_bar*de_dxt2
          vsbb(i)  = vsbb(i) + dec_bar * de_dxt2 / (rb * r53)
          if (sb < 8.0_wp * rb * tt) then
            vrb(i)  = vrb(i)  - daux_bar * (aux / rb)
            vsbb(i) = vsbb(i) + daux_bar / (8.0_wp * rb * tt)
            vtb(i)  = vtb(i)  - daux_bar * (aux / tt)
          end if
        end if
      end if
    end do
    ! Keep c0_pol referenced cleanly (only used in single-spin formula when par_def=0)
    if (c0_pol < -1.0e300_wp) zk(1) = zk(1)
  end subroutine c_tpss_uks_01

  !-----------------------------------------------------------------------------
  ! r2scan_c_point_01: Core r2SCAN correlation evaluator (ec + exact reverse-mode
  !   1st derivatives w.r.t. rho, rs, z, xt2, sigtot, tautot) for both const-z
  !   and general-z spin-polarized points.
  !   Ref: Furness et al., JPCL 11, 8208 (2020) & Erratum JPCL 11, 9248 (2020).
  !-----------------------------------------------------------------------------
  pure subroutine r2scan_c_point_01(ideriv, is_constz, ipol, ff, dfc2, rho, r53, rs, z, stot, xt2, tautot, &
      ec, rho_bar, rs_bar, z_bar, xt2_bar, stot_bar, tau_bar)
    integer,  intent(in)  :: ideriv, ipol
    logical,  intent(in)  :: is_constz
    real(wp), intent(in)  :: ff(0:7), dfc2, rho, r53, rs, z, stot, xt2, tautot
    real(wp), intent(out) :: ec, rho_bar, rs_bar, z_bar, xt2_bar, stot_bar, tau_bar
    real(wp), parameter :: INV_DP4  = 1.0_wp / (R2SCAN_DP2**4)
    real(wp), parameter :: INV_FZ20 = 1.0_wp / PW92_FZ20_1
    real(wp), parameter :: GC_C     = SCAN_G_CNST * (CBRT2 - 1.0_wp)
    real(wp), parameter :: K_R2C    = K_FACTOR_C / CBRT2_2
    real(wp) :: s2, phi, dphi, phi2, phi3, dphi3, t2, fz, dfz, fzk, dfzk, z3, z4, z11, z12, gc, dgc_dz
    real(wp) :: sq, u0, du0, d2u0, elda0, delda0, d2elda0, elsda0, delsda0
    real(wp) :: g1, dg1, d2g1, g2, dg2, d2g2, g3, dg3, d2g3, elsda1, delsda1, d2elsda1, delsda1_dz, ddelsda1_dz
    real(wp) :: gp3, u_ep, epbe, depbe_du, den_b, b_rs, db_drs, y_r2, edp, num_dy, dy
    real(wp) :: arg_y, l1_y, om_g, h1_r2, ec1, l1_inf, om_ginf, e_inf, h0_r2, ec0
    real(wp) :: tauw, den_a, alpha, fa, dfa_da
    real(wp) :: ec1_b, ec0_b, fa_b, alpha_b, fzk_b, h1_b, elsda1_b, phi3_b, epbe_b, om_g_b
    real(wp) :: arg_y_b, y_b, dy_b, t2_b, num_dy_b, delsda0_b, delsda1_b, elsda0_b, s2_b
    real(wp) :: gc_b, h0_b, elda0_b, om_inf_b, phi_b, u_ep_b, diff_g, diff_dg

    s2 = XT2S2 * xt2
    if (is_constz) then
      if (ipol == 0) then
        phi = 1.0_wp; phi3 = 1.0_wp; fzk = 1.0_wp; gc = 1.0_wp
      else
        phi = 1.0_wp / CBRT2; phi3 = 0.5_wp; fzk = CBRT2_2; gc = 0.0_wp
      end if
      dphi = 0.0_wp; dphi3 = 0.0_wp; fz = 0.0_wp; dfz = 0.0_wp; dfzk = 0.0_wp; dgc_dz = 0.0_wp
      call pw92_g_012(1, ipol + 1, rs, elsda1, delsda1, d2elsda1)
      delsda1_dz = 0.0_wp; ddelsda1_dz = 0.0_wp
    else
      call mphi_01(z, phi, dphi)
      phi2  = phi * phi; phi3 = phi2 * phi; dphi3 = 3.0_wp * phi2 * dphi
      call f_zeta_01(z, fz, dfz)
      call f_zeta_k_01(z, fzk, dfzk)
      z3     = z * z * z; z4 = z3 * z; z11 = z4 * z4 * z3; z12 = z11 * z
      gc     = (1.0_wp - GC_C * fz) * (1.0_wp - z12)
      dgc_dz = (-GC_C * dfz)*(1.0_wp - z12) - 12.0_wp * z11 * (1.0_wp - GC_C * fz)
      call pw92_g_012(1, 1, rs, g1, dg1, d2g1)
      call pw92_g_012(1, 2, rs, g2, dg2, d2g2)
      call pw92_g_012(1, 3, rs, g3, dg3, d2g3)
      diff_g      = g2  - g1  + g3  * INV_FZ20
      diff_dg     = dg2 - dg1 + dg3 * INV_FZ20
      elsda1      = g1   + z4 * fz * diff_g   - fz * g3   * INV_FZ20
      delsda1     = dg1  + z4 * fz * diff_dg  - fz * dg3  * INV_FZ20
      d2elsda1    = d2g1 + z4 * fz * (d2g2 - d2g1 + d2g3*INV_FZ20) - fz * d2g3 * INV_FZ20
      delsda1_dz  = (4.0_wp*z3*fz + z4*dfz)*diff_g  - dfz*g3 *INV_FZ20
      ddelsda1_dz = (4.0_wp*z3*fz + z4*dfz)*diff_dg - dfz*dg3*INV_FZ20
    end if

    t2      = xt2 / (16.0_wp * CBRT2_2 * phi * phi * rs)
    sq      = sqrt(rs)
    u0      = 1.0_wp + SCAN_B2C * sq + SCAN_B3C * rs
    du0     = 0.5_wp * SCAN_B2C / sq + SCAN_B3C
    d2u0    = -0.25_wp * SCAN_B2C / (rs * sq)
    elda0   = -SCAN_B1C / u0
    delda0  =  SCAN_B1C * du0 / (u0 * u0)
    d2elda0 =  SCAN_B1C * (d2u0 * u0 - 2.0_wp * du0 * du0) / (u0 * u0 * u0)
    elsda0  = elda0  * gc
    delsda0 = delda0 * gc

    gp3      = GAMMA_PBE * phi3
    u_ep     = -elsda1 / gp3
    epbe     = sc_expm1(u_ep)
    den_b    = 1.0_wp + 0.1778_wp * rs
    b_rs     = BETA_PBE * (1.0_wp + 0.1_wp * rs) / den_b
    y_r2     = b_rs * t2 / (GAMMA_PBE * epbe)
    edp      = exp(-(s2 * s2) * INV_DP4)
    num_dy   = 20.0_wp * rs * (delsda0 - delsda1) - 45.0_wp * R2SCAN_ETA * (elsda0 - elsda1)
    dy       = (dfc2 / (27.0_wp * GAMMA_PBE * fzk * phi3 * epbe)) * num_dy * s2 * edp
    arg_y    = 4.0_wp * (y_r2 - dy)
    l1_y     = sc_log1p(arg_y)
    om_g     = -sc_expm1(-0.25_wp * l1_y)
    h1_r2    = gp3 * sc_log1p(epbe * om_g)
    ec1      = elsda1 + h1_r2

    if (is_constz .and. ipol == 1) then
      ec0 = 0.0_wp; om_ginf = 0.0_wp; e_inf = 0.0_wp; h0_r2 = 0.0_wp
    else
      l1_inf  = sc_log1p(4.0_wp * SCAN_CHI_INF * s2)
      om_ginf = -sc_expm1(-0.25_wp * l1_inf)
      e_inf   = sc_expm1(-elda0 / SCAN_B1C)
      h0_r2   = SCAN_B1C * sc_log1p(e_inf * om_ginf)
      ec0     = (elda0 + h0_r2) * gc
    end if

    tauw  = stot / (8.0_wp * rho)
    den_a = K_R2C * fzk * r53 + R2SCAN_ETA * tauw
    alpha = (tautot - tauw) / den_a
    call r2scan_f_alpha_01(alpha, R2SCAN_C1C, R2SCAN_C2C, R2SCAN_DC, ff, fa, dfa_da)
    ec = ec1 + fa * (ec0 - ec1)

    if (ideriv == 0) then
      rho_bar = 0.0_wp; rs_bar = 0.0_wp; z_bar = 0.0_wp
      xt2_bar = 0.0_wp; stot_bar = 0.0_wp; tau_bar = 0.0_wp
      return
    end if

    ! Reverse-mode adjoints of ec w.r.t. (rho, rs, z, xt2, stot, tautot)
    rho_bar = 0.0_wp; rs_bar = 0.0_wp; z_bar = 0.0_wp
    xt2_bar = 0.0_wp; stot_bar = 0.0_wp; tau_bar = 0.0_wp

    ec1_b   = 1.0_wp - fa
    ec0_b   = fa
    fa_b    = ec0 - ec1

    ! Backprop through alpha = (tautot - tauw) / (K_R2C * fzk * r53 + R2SCAN_ETA * tauw)
    alpha_b  = fa_b * dfa_da
    tau_bar  = alpha_b / den_a
    stot_bar = -(alpha_b / den_a) * (1.0_wp + alpha * R2SCAN_ETA) / (8.0_wp * rho)
    rho_bar  = (alpha_b / den_a) * ((1.0_wp + alpha * R2SCAN_ETA) * (tauw / rho) &
               - alpha * (5.0_wp/3.0_wp) * K_R2C * fzk * (r53 / rho))
    fzk_b    = -alpha_b * alpha * K_R2C * r53 / den_a

    ! Backprop through ec0 = (elda0 + h0_r2) * gc
    elda0_b = 0.0_wp; gc_b = 0.0_wp; s2_b = 0.0_wp
    if (.not. (is_constz .and. ipol == 1)) then
      gc_b     = gc_b + ec0_b * (elda0 + h0_r2)
      h0_b     = ec0_b * gc
      elda0_b  = elda0_b + h0_b * (1.0_wp - exp(-elda0 / SCAN_B1C) * om_ginf / (1.0_wp + e_inf * om_ginf))
      om_inf_b = h0_b * SCAN_B1C * e_inf / (1.0_wp + e_inf * om_ginf)
      s2_b     = s2_b + om_inf_b * exp(-0.25_wp * l1_inf) * SCAN_CHI_INF / (1.0_wp + 4.0_wp * SCAN_CHI_INF * s2)
    end if

    ! Backprop through ec1 = elsda1 + h1_r2
    elsda1_b = ec1_b
    h1_b     = ec1_b
    phi3_b   = h1_b * GAMMA_PBE * sc_log1p(epbe * om_g)
    epbe_b   = h1_b * gp3 * om_g / (1.0_wp + epbe * om_g)
    om_g_b   = h1_b * gp3 * epbe / (1.0_wp + epbe * om_g)
    arg_y_b  = om_g_b * 0.25_wp * exp(-0.25_wp * l1_y) / (1.0_wp + arg_y)
    y_b      =  4.0_wp * arg_y_b
    dy_b     = -4.0_wp * arg_y_b

    ! Backprop through dy
    fzk_b     = fzk_b  - dy_b * (dy / fzk)
    phi3_b    = phi3_b - dy_b * (dy / phi3)
    epbe_b    = epbe_b - dy_b * (dy / epbe)
    s2_b      = s2_b   + dy_b * (dfc2 / (27.0_wp * GAMMA_PBE * fzk * phi3 * epbe)) * num_dy * edp &
                         * (1.0_wp - 2.0_wp * s2 * s2 * INV_DP4)
    num_dy_b  = dy_b * (dfc2 / (27.0_wp * GAMMA_PBE * fzk * phi3 * epbe)) * s2 * edp
    rs_bar    = rs_bar + num_dy_b * 20.0_wp * (delsda0 - delsda1)
    delsda0_b =  num_dy_b * 20.0_wp * rs
    delsda1_b = -num_dy_b * 20.0_wp * rs
    elsda0_b  = -num_dy_b * 45.0_wp * R2SCAN_ETA
    elsda1_b  = elsda1_b + num_dy_b * 45.0_wp * R2SCAN_ETA

    ! Backprop through y_r2 = b_rs * t2 / (GAMMA_PBE * epbe)
    db_drs = BETA_PBE * (0.1_wp - 0.1778_wp) / (den_b * den_b)
    rs_bar = rs_bar + y_b * (db_drs * t2 / (GAMMA_PBE * epbe))
    t2_b   = y_b * (b_rs / (GAMMA_PBE * epbe))
    epbe_b = epbe_b - y_b * (y_r2 / epbe)

    ! Backprop through epbe = expm1(-elsda1 / gp3)
    depbe_du = exp(u_ep)
    u_ep_b   = epbe_b * depbe_du
    elsda1_b = elsda1_b - u_ep_b / gp3
    phi3_b   = phi3_b   - u_ep_b * (u_ep / phi3)

    ! Backprop through elsda0, delsda0, elsda1, delsda1
    elda0_b = elda0_b + elsda0_b * gc
    gc_b    = gc_b    + elsda0_b * elda0 + delsda0_b * delda0
    rs_bar  = rs_bar  + elda0_b * delda0 + delsda0_b * d2elda0 * gc &
                      + elsda1_b * delsda1 + delsda1_b * d2elsda1

    ! Backprop through t2 and s2
    xt2_bar = xt2_bar + s2_b * XT2S2 + t2_b / (16.0_wp * CBRT2_2 * phi * phi * rs)
    rs_bar  = rs_bar  - t2_b * (t2 / rs)
    phi_b   = 3.0_wp * phi * phi * phi3_b - 2.0_wp * t2_b * (t2 / phi)

    if (.not. is_constz) then
      z_bar = phi_b * dphi + fzk_b * dfzk + gc_b * dgc_dz + elsda1_b * delsda1_dz + delsda1_b * ddelsda1_dz
    end if
  end subroutine r2scan_c_point_01

  !-----------------------------------------------------------------------------
  ! c_r2scan_rks_01 / c_r2scan_uks_01: Vectorized r2SCAN meta-GGA correlation
  !   (ideriv = 0, 1).
  !-----------------------------------------------------------------------------
  pure subroutine c_r2scan_rks_01(ideriv, n, rho, sig, tau, zk, vr, vs, vt)
    integer,  intent(in)    :: ideriv, n
    real(wp), intent(in)    :: rho(n), sig(n), tau(n)
    real(wp), intent(inout) :: zk(n), vr(n), vs(n), vt(n)
    real(wp) :: ff(0:7), dfc2, r, r13, r53, rs, xt2, ec
    real(wp) :: rho_b, rs_b, z_b, xt2_b, stot_b, tau_b
    integer  :: i, k
    call r2scan_poly_coeffs(R2SCAN_C1C, R2SCAN_C2C, R2SCAN_DC, ff)
    dfc2 = 0.0_wp
    do k = 1, 7; dfc2 = dfc2 + real(k, wp) * ff(k); end do

    do i = 1, n
      r = rho(i)
      if (r > MGGA_TOL) then
        r13 = r**(1.0_wp/3.0_wp); r53 = r * r13 * r13
        rs  = RS_FACTOR / r13; xt2 = sig(i) / (r * r53)
        call r2scan_c_point_01(ideriv, .true., 0, ff, dfc2, r, r53, rs, 0.0_wp, sig(i), xt2, tau(i), &
            ec, rho_b, rs_b, z_b, xt2_b, stot_b, tau_b)
        zk(i) = zk(i) + r * ec
        if (ideriv > 0) then
          vr(i) = vr(i) + ec + r * rho_b - (1.0_wp/3.0_wp)*rs*rs_b - (8.0_wp/3.0_wp)*xt2*xt2_b
          vs(i) = vs(i) + xt2_b / r53 + r * stot_b
          vt(i) = vt(i) + r * tau_b
        end if
      end if
    end do
  end subroutine c_r2scan_rks_01

  pure subroutine c_r2scan_uks_01(ideriv, n, rhoa, rhob, saa, sab, sbb, taua, taub, &
      zk, vra, vrb, vsaa, vsab, vsbb, vta, vtb)
    integer,  intent(in)    :: ideriv, n
    real(wp), intent(in)    :: rhoa(n), rhob(n), saa(n), sab(n), sbb(n), taua(n), taub(n)
    real(wp), intent(inout) :: zk(n), vra(n), vrb(n), vsaa(n), vsab(n), vsbb(n), vta(n), vtb(n)
    real(wp) :: ff(0:7), dfc2, ra, rb, rho, z, r13, r53, rs, stot, xt2, tt, ec
    real(wp) :: rho_b, rs_b, z_b, xt2_b, stot_b, tau_b, vb, vs, vt_s
    integer  :: i, k
    call r2scan_poly_coeffs(R2SCAN_C1C, R2SCAN_C2C, R2SCAN_DC, ff)
    dfc2 = 0.0_wp
    do k = 1, 7; dfc2 = dfc2 + real(k, wp) * ff(k); end do

    do i = 1, n
      ra = rhoa(i); rb = rhob(i)
      if (ra > MGGA_TOL .and. rb > MGGA_TOL) then
        rho  = ra + rb; z = (ra - rb) / rho
        r13  = rho**(1.0_wp/3.0_wp); r53 = rho * r13 * r13; rs = RS_FACTOR / r13
        stot = max(saa(i) + 2.0_wp*sab(i) + sbb(i), 0.0_wp)
        xt2  = stot / (rho * r53)
        tt   = taua(i) + taub(i)
        call r2scan_c_point_01(ideriv, .false., 0, ff, dfc2, rho, r53, rs, z, stot, xt2, tt, &
            ec, rho_b, rs_b, z_b, xt2_b, stot_b, tau_b)
        zk(i) = zk(i) + rho * ec
        if (ideriv > 0) then
          vb      = ec + rho * rho_b - (1.0_wp/3.0_wp)*rs*rs_b - (8.0_wp/3.0_wp)*xt2*xt2_b
          vra(i)  = vra(i) + vb + (1.0_wp - z) * z_b
          vrb(i)  = vrb(i) + vb - (1.0_wp + z) * z_b
          vs      = xt2_b / r53 + rho * stot_b
          vsaa(i) = vsaa(i) + vs
          vsab(i) = vsab(i) + 2.0_wp * vs
          vsbb(i) = vsbb(i) + vs
          vt_s    = rho * tau_b
          vta(i)  = vta(i) + vt_s
          vtb(i)  = vtb(i) + vt_s
        end if
      else if (ra > MGGA_TOL) then
        r13 = ra**(1.0_wp/3.0_wp); r53 = ra * r13 * r13; rs = RS_FACTOR / r13
        xt2 = saa(i) / (ra * r53)
        call r2scan_c_point_01(ideriv, .true., 1, ff, dfc2, ra, r53, rs, 1.0_wp, saa(i), xt2, taua(i), &
            ec, rho_b, rs_b, z_b, xt2_b, stot_b, tau_b)
        zk(i) = zk(i) + ra * ec
        if (ideriv > 0) then
          vra(i)  = vra(i) + ec + ra * rho_b - (1.0_wp/3.0_wp)*rs*rs_b - (8.0_wp/3.0_wp)*xt2*xt2_b
          vsaa(i) = vsaa(i) + xt2_b / r53 + ra * stot_b
          vta(i)  = vta(i) + ra * tau_b
        end if
      else if (rb > MGGA_TOL) then
        r13 = rb**(1.0_wp/3.0_wp); r53 = rb * r13 * r13; rs = RS_FACTOR / r13
        xt2 = sbb(i) / (rb * r53)
        call r2scan_c_point_01(ideriv, .true., 1, ff, dfc2, rb, r53, rs, 1.0_wp, sbb(i), xt2, taub(i), &
            ec, rho_b, rs_b, z_b, xt2_b, stot_b, tau_b)
        zk(i) = zk(i) + rb * ec
        if (ideriv > 0) then
          vrb(i)  = vrb(i) + ec + rb * rho_b - (1.0_wp/3.0_wp)*rs*rs_b - (8.0_wp/3.0_wp)*xt2*xt2_b
          vsbb(i) = vsbb(i) + xt2_b / r53 + rb * stot_b
          vtb(i)  = vtb(i) + rb * tau_b
        end if
      end if
    end do
  end subroutine c_r2scan_uks_01

  !-----------------------------------------------------------------------------
  ! c_b97_rks_01 / c_b97_uks_01: Vectorized Stoll-PW92 B97-type GGA correlation
  !   Shared by B97, HCTH/407, and wB97X-D via parameter arrays css(5), cab(5)
  !   (gam_ss = 0.2, gam_ab = 0.006, imod = 0; ideriv = 0, 1).
  !-----------------------------------------------------------------------------
  pure subroutine c_b97_rks_01(ideriv, css, cab, n, rho, sig, zk, vr, vs)
    integer,  intent(in)    :: ideriv, n
    real(wp), intent(in)    :: css(5), cab(5), rho(n), sig(n)
    real(wp), intent(inout) :: zk(n), vr(n), vs(n)
    real(wp), parameter :: XS2_FAC = 0.25_wp * (2.0_wp**(8.0_wp/3.0_wp))
    real(wp) :: r, r13, r53, rs, rs_s, xt2, xs2
    real(wp) :: g1, dg1, g2, dg2, e_par, de_par, e_perp, de_perp, gss, dgss, gab, dgab
    integer  :: i
    do i = 1, n
      r = rho(i)
      if (r > DENS_TOL) then
        r13  = r**(1.0_wp/3.0_wp); r53 = r * r13 * r13
        rs   = RS_FACTOR / r13; rs_s = CBRT2 * rs
        xt2  = sig(i) / (r * r53); xs2 = XS2_FAC * xt2
        call pw92_g_01(0, 1, rs,   g1, dg1)
        call pw92_g_01(0, 2, rs_s, g2, dg2)
        call b97_g_01(0.2_wp,   css, xs2, gss, dgss)
        call b97_g_01(0.006_wp, cab, xs2, gab, dgab)
        e_par  = g2
        e_perp = g1 - g2
        zk(i)  = zk(i) + r * (e_par * gss + e_perp * gab)
        if (ideriv > 0) then
          de_par  = dg2 * CBRT2
          de_perp = dg1 - de_par
          vr(i)   = vr(i) + (e_par*gss + e_perp*gab) &
                          - (1.0_wp/3.0_wp)*rs*(de_par*gss + de_perp*gab) &
                          - (8.0_wp/3.0_wp)*xs2*(e_par*dgss + e_perp*dgab)
          vs(i)   = vs(i) + (XS2_FAC / r53) * (e_par*dgss + e_perp*dgab)
        end if
      end if
    end do
  end subroutine c_b97_rks_01

  pure subroutine c_b97_uks_01(ideriv, css, cab, n, rhoa, rhob, saa, sbb, zk, vra, vrb, vsaa, vsbb)
    integer,  intent(in)    :: ideriv, n
    real(wp), intent(in)    :: css(5), cab(5), rhoa(n), rhob(n), saa(n), sbb(n)
    real(wp), intent(inout) :: zk(n), vra(n), vrb(n), vsaa(n), vsbb(n)
    real(wp) :: ra, rb, ra13, rb13, ra53, rb53, rsa, rsb, xa2, xb2
    real(wp) :: g2a, dg2a, g2b, dg2b, gssa, dgssa, gssb, dgssb
    real(wp) :: fc_ab, df_dra, df_drb, gab, dgab
    logical  :: ha, hb
    integer  :: i
    do i = 1, n
      ra = rhoa(i); rb = rhob(i)
      ha = (ra > DENS_TOL); hb = (rb > DENS_TOL)
      xa2 = 0.0_wp; xb2 = 0.0_wp; ra53 = 1.0_wp; rb53 = 1.0_wp
      if (ha) then
        ra13 = ra**(1.0_wp/3.0_wp); ra53 = ra * ra13 * ra13; rsa = RS_FACTOR / ra13
        xa2  = saa(i) / (ra * ra53)
        call pw92_g_01(0, 2, rsa, g2a, dg2a)
        call b97_g_01(0.2_wp, css, xa2, gssa, dgssa)
        zk(i) = zk(i) + ra * g2a * gssa
        if (ideriv > 0) then
          vra(i)  = vra(i)  + (g2a - (1.0_wp/3.0_wp)*rsa*dg2a)*gssa - (8.0_wp/3.0_wp)*g2a*xa2*dgssa
          vsaa(i) = vsaa(i) + g2a * dgssa / ra53
        end if
      end if
      if (hb) then
        rb13 = rb**(1.0_wp/3.0_wp); rb53 = rb * rb13 * rb13; rsb = RS_FACTOR / rb13
        xb2  = sbb(i) / (rb * rb53)
        call pw92_g_01(0, 2, rsb, g2b, dg2b)
        call b97_g_01(0.2_wp, css, xb2, gssb, dgssb)
        zk(i) = zk(i) + rb * g2b * gssb
        if (ideriv > 0) then
          vrb(i)  = vrb(i)  + (g2b - (1.0_wp/3.0_wp)*rsb*dg2b)*gssb - (8.0_wp/3.0_wp)*g2b*xb2*dgssb
          vsbb(i) = vsbb(i) + g2b * dgssb / rb53
        end if
      end if
      if (ha .and. hb) then
        call pw92_stoll_perp_vol_01(ideriv, 0, ra, rb, fc_ab, df_dra, df_drb)
        call b97_g_01(0.006_wp, cab, 0.5_wp*(xa2 + xb2), gab, dgab)
        zk(i) = zk(i) + fc_ab * gab
        if (ideriv > 0) then
          vra(i)  = vra(i)  + df_dra * gab - fc_ab * dgab * (4.0_wp/3.0_wp) * (xa2 / ra)
          vrb(i)  = vrb(i)  + df_drb * gab - fc_ab * dgab * (4.0_wp/3.0_wp) * (xb2 / rb)
          vsaa(i) = vsaa(i) + fc_ab * dgab * (0.5_wp / (ra * ra53))
          vsbb(i) = vsbb(i) + fc_ab * dgab * (0.5_wp / (rb * rb53))
        end if
      end if
    end do
  end subroutine c_b97_uks_01

  !-----------------------------------------------------------------------------
  ! c_b97mv_rks_01 / c_b97mv_uks_01: Vectorized B97M-rV and wB97M-V semilocal
  !   meta-GGA correlation (excluding nonlocal rVV10/VV10; ideriv = 0, 1).
  !   Refs: Mardirossian & Head-Gordon, JCP 142, 074111 (2015); JCP 144, 214110 (2016).
  !-----------------------------------------------------------------------------
  pure subroutine c_b97mv_rks_01(ideriv, nss, css, np_ss, mp_ss, nos, cos_c, np_os, mp_os, &
      n, rho, sig, tau, zk, vr, vs, vt)
    integer,  intent(in)    :: ideriv, nss, np_ss(nss), mp_ss(nss), nos, np_os(nos), mp_os(nos), n
    real(wp), intent(in)    :: css(nss), cos_c(nos), rho(n), sig(n), tau(n)
    real(wp), intent(inout) :: zk(n), vr(n), vs(n), vt(n)
    real(wp), parameter :: XS2_FAC = 0.25_wp * (2.0_wp**(8.0_wp/3.0_wp))
    real(wp) :: r, r13, r53, rs, rs_s, xs2, ts, invkt, vs_w, dvs_dt
    real(wp) :: g1, dg1, g2, dg2, e_par, de_par, e_perp, de_perp
    real(wp) :: gss, dgss_x, dgss_v, gos, dgos_x, dgos_v, df_x, df_t
    integer  :: i
    do i = 1, n
      r = rho(i)
      if (r > MGGA_TOL) then
        r13   = r**(1.0_wp/3.0_wp); r53 = r * r13 * r13
        rs    = RS_FACTOR / r13; rs_s = CBRT2 * rs
        xs2   = XS2_FAC * sig(i) / (r * r53)
        ts    = CBRT2_2 * tau(i) / r53
        invkt = 1.0_wp / (K_FACTOR_C + ts)
        vs_w  = 2.0_wp * K_FACTOR_C * invkt
        call pw92_g_01(1, 1, rs,   g1, dg1)
        call pw92_g_01(1, 2, rs_s, g2, dg2)
        call b97mv_g_01(0.2_wp,   nss, css,   np_ss, mp_ss, xs2, vs_w, gss, dgss_x, dgss_v)
        call b97mv_g_01(0.006_wp, nos, cos_c, np_os, mp_os, xs2, vs_w, gos, dgos_x, dgos_v)
        e_par  = g2
        e_perp = g1 - g2
        zk(i)  = zk(i) + r * (e_par * gss + e_perp * gos)
        if (ideriv > 0) then
          dvs_dt  = -vs_w * invkt
          de_par  = dg2 * CBRT2
          de_perp = dg1 - de_par
          df_x    = e_par * dgss_x + e_perp * dgos_x
          df_t    = (e_par * dgss_v + e_perp * dgos_v) * dvs_dt
          vr(i)   = vr(i) + (e_par*gss + e_perp*gos) &
                          - (1.0_wp/3.0_wp)*rs*(de_par*gss + de_perp*gos) &
                          - (8.0_wp/3.0_wp)*xs2*df_x - (5.0_wp/3.0_wp)*ts*df_t
          vs(i)   = vs(i) + (XS2_FAC / r53) * df_x
          vt(i)   = vt(i) + (CBRT2_2 * r / r53) * df_t
        end if
      end if
    end do
  end subroutine c_b97mv_rks_01

  pure subroutine c_b97mv_uks_01(ideriv, nss, css, np_ss, mp_ss, nos, cos_c, np_os, mp_os, &
      n, rhoa, rhob, saa, sbb, taua, taub, zk, vra, vrb, vsaa, vsbb, vta, vtb)
    integer,  intent(in)    :: ideriv, nss, np_ss(nss), mp_ss(nss), nos, np_os(nos), mp_os(nos), n
    real(wp), intent(in)    :: css(nss), cos_c(nos), rhoa(n), rhob(n), saa(n), sbb(n), taua(n), taub(n)
    real(wp), intent(inout) :: zk(n), vra(n), vrb(n), vsaa(n), vsbb(n), vta(n), vtb(n)
    real(wp) :: ra, rb, ra13, rb13, ra53, rb53, rsa, rsb, xa2, xb2, ta, tb
    real(wp) :: invk, va, dva_dt, vb_w, dvb_dt, g2a, dg2a, g2b, dg2b
    real(wp) :: gssa, dgssa_x, dgssa_v, gssb, dgssb_x, dgssb_v
    real(wp) :: hm, dhm_dta, dhm_dtb, inv_os, vos, dvos_dhm, fc_ab, df_dra, df_drb
    real(wp) :: gos, dgos_x, dgos_v, df_dta, df_dtb, rat
    logical  :: ha, hb
    integer  :: i
    do i = 1, n
      ra = rhoa(i); rb = rhob(i)
      ha = (ra > MGGA_TOL); hb = (rb > MGGA_TOL)
      xa2 = 0.0_wp; xb2 = 0.0_wp; ta = 0.0_wp; tb = 0.0_wp; ra53 = 1.0_wp; rb53 = 1.0_wp
      if (ha) then
        ra13 = ra**(1.0_wp/3.0_wp); ra53 = ra * ra13 * ra13; rsa = RS_FACTOR / ra13
        xa2  = saa(i) / (ra * ra53)
        ta   = taua(i) / ra53
        invk = 1.0_wp / (K_FACTOR_C + ta)
        va   = 2.0_wp * K_FACTOR_C * invk
        call pw92_g_01(1, 2, rsa, g2a, dg2a)
        call b97mv_g_01(0.2_wp, nss, css, np_ss, mp_ss, xa2, va, gssa, dgssa_x, dgssa_v)
        zk(i) = zk(i) + ra * g2a * gssa
        if (ideriv > 0) then
          dva_dt  = -va * invk
          vra(i)  = vra(i)  + (g2a - (1.0_wp/3.0_wp)*rsa*dg2a)*gssa &
                            - g2a*((8.0_wp/3.0_wp)*xa2*dgssa_x + (5.0_wp/3.0_wp)*ta*dgssa_v*dva_dt)
          vsaa(i) = vsaa(i) + g2a * dgssa_x / ra53
          vta(i)  = vta(i)  + (ra / ra53) * g2a * dgssa_v * dva_dt
        end if
      end if
      if (hb) then
        rb13 = rb**(1.0_wp/3.0_wp); rb53 = rb * rb13 * rb13; rsb = RS_FACTOR / rb13
        xb2  = sbb(i) / (rb * rb53)
        tb   = taub(i) / rb53
        invk = 1.0_wp / (K_FACTOR_C + tb)
        vb_w = 2.0_wp * K_FACTOR_C * invk
        call pw92_g_01(1, 2, rsb, g2b, dg2b)
        call b97mv_g_01(0.2_wp, nss, css, np_ss, mp_ss, xb2, vb_w, gssb, dgssb_x, dgssb_v)
        zk(i) = zk(i) + rb * g2b * gssb
        if (ideriv > 0) then
          dvb_dt  = -vb_w * invk
          vrb(i)  = vrb(i)  + (g2b - (1.0_wp/3.0_wp)*rsb*dg2b)*gssb &
                            - g2b*((8.0_wp/3.0_wp)*xb2*dgssb_x + (5.0_wp/3.0_wp)*tb*dgssb_v*dvb_dt)
          vsbb(i) = vsbb(i) + g2b * dgssb_x / rb53
          vtb(i)  = vtb(i)  + (rb / rb53) * g2b * dgssb_v * dvb_dt
        end if
      end if
      if (ha .and. hb) then
        if (tb <= ta) then
          if (ta <= TAU_FLOOR) then
            hm = 0.0_wp; dhm_dta = 0.0_wp; dhm_dtb = 0.0_wp
          else
            rat     = tb / ta
            hm      = tb / (1.0_wp + rat)
            dhm_dta = (rat / (1.0_wp + rat))**2
            dhm_dtb = 1.0_wp / ((1.0_wp + rat)**2)
          end if
        else
          if (tb <= TAU_FLOOR) then
            hm = 0.0_wp; dhm_dta = 0.0_wp; dhm_dtb = 0.0_wp
          else
            rat     = ta / tb
            hm      = ta / (1.0_wp + rat)
            dhm_dta = 1.0_wp / ((1.0_wp + rat)**2)
            dhm_dtb = (rat / (1.0_wp + rat))**2
          end if
        end if
        inv_os   = 1.0_wp / (1.0_wp + (2.0_wp / K_FACTOR_C) * hm)
        vos      = 2.0_wp * inv_os
        dvos_dhm = -(4.0_wp / K_FACTOR_C) * inv_os * inv_os
        call pw92_stoll_perp_vol_01(ideriv, 1, ra, rb, fc_ab, df_dra, df_drb)
        call b97mv_g_01(0.006_wp, nos, cos_c, np_os, mp_os, 0.5_wp*(xa2 + xb2), vos, gos, dgos_x, dgos_v)
        zk(i) = zk(i) + fc_ab * gos
        if (ideriv > 0) then
          df_dta  = fc_ab * dgos_v * dvos_dhm * dhm_dta
          df_dtb  = fc_ab * dgos_v * dvos_dhm * dhm_dtb
          vra(i)  = vra(i)  + df_dra * gos - fc_ab * dgos_x * (4.0_wp/3.0_wp)*(xa2 / ra) - (5.0_wp/3.0_wp)*(ta/ra)*df_dta
          vrb(i)  = vrb(i)  + df_drb * gos - fc_ab * dgos_x * (4.0_wp/3.0_wp)*(xb2 / rb) - (5.0_wp/3.0_wp)*(tb/rb)*df_dtb
          vsaa(i) = vsaa(i) + fc_ab * dgos_x * (0.5_wp / (ra * ra53))
          vsbb(i) = vsbb(i) + fc_ab * dgos_x * (0.5_wp / (rb * rb53))
          vta(i)  = vta(i)  + df_dta / ra53
          vtb(i)  = vtb(i)  + df_dtb / rb53
        end if
      end if
    end do
  end subroutine c_b97mv_uks_01

  !-----------------------------------------------------------------------------
  ! c_m062x_rks_01 / c_m062x_uks_01: Vectorized M06-2X meta-GGA correlation
  !   (ideriv = 0, 1).
  !   Ref: Zhao & Truhlar, Theor. Chem. Acc. 120, 215 (2008).
  !-----------------------------------------------------------------------------
  pure subroutine c_m062x_rks_01(ideriv, n, rho, sig, tau, zk, vr, vs, vt)
    integer,  intent(in)    :: ideriv, n
    real(wp), intent(in)    :: rho(n), sig(n), tau(n)
    real(wp), intent(inout) :: zk(n), vr(n), vs(n), vt(n)
    real(wp), parameter :: XS2_FAC = 0.25_wp * (2.0_wp**(8.0_wp/3.0_wp))
    real(wp), parameter :: FERMI_C = 4.0_wp / (M062X_FERMI_D_CNST**2)
    real(wp) :: r, r13, r53, rs, rs_s, xs2, ts, ds, dds_x, dds_t, dc, ddc_t
    real(wp) :: g1, dg1, g2, dg2, e_par, de_par, e_perp, de_perp
    real(wp) :: bss, dbss_x, gvt_ss, dgvt_ss_x, dgvt_ss_z, fpar, dfpar_x, dfpar_t
    real(wp) :: bab, dbab_x, gvt_ab, dgvt_ab_x, dgvt_ab_z, fperp, dfperp_x, dfperp_t
    real(wp) :: df_x, df_t
    integer  :: i
    do i = 1, n
      r = rho(i)
      if (r > MGGA_TOL) then
        r13  = r**(1.0_wp/3.0_wp); r53 = r * r13 * r13
        rs   = RS_FACTOR / r13; rs_s = CBRT2 * rs
        xs2  = XS2_FAC * sig(i) / (r * r53)
        ts   = CBRT2_2 * max(tau(i), TAU_FLOOR) / r53
        ds   = (8.0_wp * ts - xs2) / (8.0_wp * ts)
        if (ts > 1.0e-8_wp) then
          dc = 1.0_wp; ddc_t = 0.0_wp
        else
          dc    = -sc_expm1(-FERMI_C * ts * ts)
          ddc_t = 2.0_wp * FERMI_C * ts * exp(-FERMI_C * ts * ts)
        end if
        call pw92_g_01(1, 1, rs,   g1, dg1)
        call pw92_g_01(1, 2, rs_s, g2, dg2)
        call b97_g_01(M062X_GAMMA_SS, M062X_CSS, xs2, bss, dbss_x)
        call gvt4_01(M062X_ALPHA_SS, M062X_DSS, xs2, 2.0_wp*(ts - K_FACTOR_C), gvt_ss, dgvt_ss_x, dgvt_ss_z)
        call b97_g_01(M062X_GAMMA_AB, M062X_CAB, 2.0_wp*xs2, bab, dbab_x)
        call gvt4_01(M062X_ALPHA_AB, M062X_DAB, 2.0_wp*xs2, 4.0_wp*(ts - K_FACTOR_C), gvt_ab, dgvt_ab_x, dgvt_ab_z)

        e_par  = g2; e_perp = g1 - g2
        fpar   = (bss * dc + gvt_ss) * ds
        fperp  = bab + gvt_ab
        zk(i)  = zk(i) + r * (e_par * fpar + e_perp * fperp)
        if (ideriv > 0) then
          dds_x    = -1.0_wp / (8.0_wp * ts)
          dds_t    = xs2 / (8.0_wp * ts * ts)
          dfpar_x  = (dbss_x * dc + dgvt_ss_x) * ds + (bss * dc + gvt_ss) * dds_x
          dfpar_t  = (bss * ddc_t + 2.0_wp * dgvt_ss_z) * ds + (bss * dc + gvt_ss) * dds_t
          dfperp_x = 2.0_wp * (dbab_x + dgvt_ab_x)
          dfperp_t = 4.0_wp * dgvt_ab_z
          de_par   = dg2 * CBRT2
          de_perp  = dg1 - de_par
          df_x     = e_par * dfpar_x + e_perp * dfperp_x
          df_t     = e_par * dfpar_t + e_perp * dfperp_t
          vr(i)    = vr(i) + (e_par*fpar + e_perp*fperp) &
                           - (1.0_wp/3.0_wp)*rs*(de_par*fpar + de_perp*fperp) &
                           - (8.0_wp/3.0_wp)*xs2*df_x - (5.0_wp/3.0_wp)*ts*df_t
          vs(i)    = vs(i) + (XS2_FAC / r53) * df_x
          vt(i)    = vt(i) + (CBRT2_2 * r / r53) * df_t
        end if
      end if
    end do
  end subroutine c_m062x_rks_01

  pure subroutine c_m062x_uks_01(ideriv, n, rhoa, rhob, saa, sbb, taua, taub, &
      zk, vra, vrb, vsaa, vsbb, vta, vtb)
    integer,  intent(in)    :: ideriv, n
    real(wp), intent(in)    :: rhoa(n), rhob(n), saa(n), sbb(n), taua(n), taub(n)
    real(wp), intent(inout) :: zk(n), vra(n), vrb(n), vsaa(n), vsbb(n), vta(n), vtb(n)
    real(wp), parameter :: FERMI_C = 4.0_wp / (M062X_FERMI_D_CNST**2)
    real(wp) :: ra, rb, ra13, rb13, ra53, rb53, rsa, rsb, xa2, xb2, ta, tb
    real(wp) :: d_s, dds_x, dds_t, dc, ddc_t, g2s, dg2s
    real(wp) :: bss, dbss_x, gvt_ss, dgvt_ss_x, dgvt_ss_z, fpar, dfpar_x, dfpar_t
    real(wp) :: fc_ab, df_dra, df_drb, bab, dbab_x, gvt_ab, dgvt_ab_x, dgvt_ab_z, fperp, df_x, df_t
    logical  :: ha, hb
    integer  :: i
    do i = 1, n
      ra = rhoa(i); rb = rhob(i)
      ha = (ra > MGGA_TOL); hb = (rb > MGGA_TOL)
      xa2 = 0.0_wp; xb2 = 0.0_wp; ta = 0.0_wp; tb = 0.0_wp; ra53 = 1.0_wp; rb53 = 1.0_wp
      if (ha) then
        ra13 = ra**(1.0_wp/3.0_wp); ra53 = ra * ra13 * ra13; rsa = RS_FACTOR / ra13
        xa2  = saa(i) / (ra * ra53)
        ta   = max(taua(i), TAU_FLOOR) / ra53
        d_s  = (8.0_wp * ta - xa2) / (8.0_wp * ta)
        if (ta > 1.0e-8_wp) then
          dc = 1.0_wp; ddc_t = 0.0_wp
        else
          dc    = -sc_expm1(-FERMI_C * ta * ta)
          ddc_t = 2.0_wp * FERMI_C * ta * exp(-FERMI_C * ta * ta)
        end if
        call pw92_g_01(1, 2, rsa, g2s, dg2s)
        call b97_g_01(M062X_GAMMA_SS, M062X_CSS, xa2, bss, dbss_x)
        call gvt4_01(M062X_ALPHA_SS, M062X_DSS, xa2, 2.0_wp*(ta - K_FACTOR_C), gvt_ss, dgvt_ss_x, dgvt_ss_z)
        fpar  = (bss * dc + gvt_ss) * d_s
        zk(i) = zk(i) + ra * g2s * fpar
        if (ideriv > 0) then
          dds_x   = -1.0_wp / (8.0_wp * ta)
          dds_t   = xa2 / (8.0_wp * ta * ta)
          dfpar_x = (dbss_x * dc + dgvt_ss_x) * d_s + (bss * dc + gvt_ss) * dds_x
          dfpar_t = (bss * ddc_t + 2.0_wp * dgvt_ss_z) * d_s + (bss * dc + gvt_ss) * dds_t
          vra(i)  = vra(i)  + (g2s - (1.0_wp/3.0_wp)*rsa*dg2s)*fpar &
                            - g2s*((8.0_wp/3.0_wp)*xa2*dfpar_x + (5.0_wp/3.0_wp)*ta*dfpar_t)
          vsaa(i) = vsaa(i) + g2s * dfpar_x / ra53
          vta(i)  = vta(i)  + (ra / ra53) * g2s * dfpar_t
        end if
      end if
      if (hb) then
        rb13 = rb**(1.0_wp/3.0_wp); rb53 = rb * rb13 * rb13; rsb = RS_FACTOR / rb13
        xb2  = sbb(i) / (rb * rb53)
        tb   = max(taub(i), TAU_FLOOR) / rb53
        d_s  = (8.0_wp * tb - xb2) / (8.0_wp * tb)
        if (tb > 1.0e-8_wp) then
          dc = 1.0_wp; ddc_t = 0.0_wp
        else
          dc    = -sc_expm1(-FERMI_C * tb * tb)
          ddc_t = 2.0_wp * FERMI_C * tb * exp(-FERMI_C * tb * tb)
        end if
        call pw92_g_01(1, 2, rsb, g2s, dg2s)
        call b97_g_01(M062X_GAMMA_SS, M062X_CSS, xb2, bss, dbss_x)
        call gvt4_01(M062X_ALPHA_SS, M062X_DSS, xb2, 2.0_wp*(tb - K_FACTOR_C), gvt_ss, dgvt_ss_x, dgvt_ss_z)
        fpar  = (bss * dc + gvt_ss) * d_s
        zk(i) = zk(i) + rb * g2s * fpar
        if (ideriv > 0) then
          dds_x   = -1.0_wp / (8.0_wp * tb)
          dds_t   = xb2 / (8.0_wp * tb * tb)
          dfpar_x = (dbss_x * dc + dgvt_ss_x) * d_s + (bss * dc + gvt_ss) * dds_x
          dfpar_t = (bss * ddc_t + 2.0_wp * dgvt_ss_z) * d_s + (bss * dc + gvt_ss) * dds_t
          vrb(i)  = vrb(i)  + (g2s - (1.0_wp/3.0_wp)*rsb*dg2s)*fpar &
                            - g2s*((8.0_wp/3.0_wp)*xb2*dfpar_x + (5.0_wp/3.0_wp)*tb*dfpar_t)
          vsbb(i) = vsbb(i) + g2s * dfpar_x / rb53
          vtb(i)  = vtb(i)  + (rb / rb53) * g2s * dfpar_t
        end if
      end if
      if (ha .and. hb) then
        call pw92_stoll_perp_vol_01(ideriv, 1, ra, rb, fc_ab, df_dra, df_drb)
        call b97_g_01(M062X_GAMMA_AB, M062X_CAB, xa2 + xb2, bab, dbab_x)
        call gvt4_01(M062X_ALPHA_AB, M062X_DAB, xa2 + xb2, 2.0_wp*(ta + tb - 2.0_wp*K_FACTOR_C), gvt_ab, dgvt_ab_x, dgvt_ab_z)
        fperp = bab + gvt_ab
        zk(i) = zk(i) + fc_ab * fperp
        if (ideriv > 0) then
          df_x    = fc_ab * (dbab_x + dgvt_ab_x)
          df_t    = fc_ab * 2.0_wp * dgvt_ab_z
          vra(i)  = vra(i)  + df_dra * fperp - (8.0_wp/3.0_wp)*(xa2/ra)*df_x - (5.0_wp/3.0_wp)*(ta/ra)*df_t
          vrb(i)  = vrb(i)  + df_drb * fperp - (8.0_wp/3.0_wp)*(xb2/rb)*df_x - (5.0_wp/3.0_wp)*(tb/rb)*df_t
          vsaa(i) = vsaa(i) + df_x / (ra * ra53)
          vsbb(i) = vsbb(i) + df_x / (rb * rb53)
          vta(i)  = vta(i)  + df_t / ra53
          vtb(i)  = vtb(i)  + df_t / rb53
        end if
      end if
    end do
  end subroutine c_m062x_uks_01

  !-----------------------------------------------------------------------------
  ! c_mn15_rks_01 / c_mn15_uks_01: Vectorized MN15-L and MN15 meta-GGA
  !   correlation (parameterized by 12-coeff arrays ca, cb; ideriv = 0, 1).
  !   Refs: Yu, He, Truhlar, JCTC 12, 1280 (2016); Chem. Sci. 7, 5032 (2016).
  !-----------------------------------------------------------------------------
  pure subroutine c_mn15_rks_01(ideriv, ca, cb, n, rho, sig, tau, zk, vr, vs, vt)
    integer,  intent(in)    :: ideriv, n
    real(wp), intent(in)    :: ca(12), cb(12), rho(n), sig(n), tau(n)
    real(wp), intent(inout) :: zk(n), vr(n), vs(n), vt(n)
    real(wp) :: ba(12), bb(12), r, r13, r53, rs, xt2, tm08, pa, dpa, pb, dpb
    real(wp) :: ec_lda, de_drs, ec_tot, dt1, dt2, dt3, ec_h, dh_drs, dh_dz, dh_dxt2
    real(wp) :: ec, dec_drs, dec_dxt2, dec_dtm
    integer  :: i
    call shift_poly_w_to_v(12, ca, ba)
    call shift_poly_w_to_v(12, cb, bb)
    do i = 1, n
      r = rho(i)
      if (r > MGGA_TOL) then
        r13  = r**(1.0_wp/3.0_wp); r53 = r * r13 * r13
        rs   = RS_FACTOR / r13; xt2 = sig(i) / (r * r53)
        tm08 = CBRT2_2 * tau(i) / r53
        call poly_w_01(12, ca, ba, tm08, pa, dpa)
        call poly_w_01(12, cb, bb, tm08, pb, dpb)
        call pw92_g_01(1, 1, rs, ec_lda, de_drs)
        call pbe_c_core_01(ideriv, 0, .true., 0, .true., rs, 0.0_wp, xt2, ec_tot, dt1, dt2, dt3, ec_h, dh_drs, dh_dz, dh_dxt2)
        ec    = pa * ec_lda + pb * ec_h
        zk(i) = zk(i) + r * ec
        if (ideriv > 0) then
          dec_drs  = pa * de_drs + pb * dh_drs
          dec_dxt2 = pb * dh_dxt2
          dec_dtm  = dpa * ec_lda + dpb * ec_h
          vr(i)    = vr(i) + ec - (1.0_wp/3.0_wp)*rs*dec_drs - (8.0_wp/3.0_wp)*xt2*dec_dxt2 - (5.0_wp/3.0_wp)*tm08*dec_dtm
          vs(i)    = vs(i) + dec_dxt2 / r53
          vt(i)    = vt(i) + (CBRT2_2 * r / r53) * dec_dtm
        end if
      end if
    end do
  end subroutine c_mn15_rks_01

  pure subroutine c_mn15_uks_01(ideriv, ca, cb, n, rhoa, rhob, saa, sab, sbb, taua, taub, &
      zk, vra, vrb, vsaa, vsab, vsbb, vta, vtb)
    integer,  intent(in)    :: ideriv, n
    real(wp), intent(in)    :: ca(12), cb(12), rhoa(n), rhob(n), saa(n), sab(n), sbb(n), taua(n), taub(n)
    real(wp), intent(inout) :: zk(n), vra(n), vrb(n), vsaa(n), vsab(n), vsbb(n), vta(n), vtb(n)
    real(wp) :: ba(12), bb(12), ra, rb, rho, z, r13, r53, rs, stot, xt2, tm08, pa, dpa, pb, dpb
    real(wp) :: ec_lda, de_drs, de_dz, ec_tot, dt1, dt2, dt3, ec_h, dh_drs, dh_dz, dh_dxt2
    real(wp) :: ec, dec_drs, dec_dz, dec_dxt2, dec_dtm, vb, vs, vt_s
    integer  :: i
    call shift_poly_w_to_v(12, ca, ba)
    call shift_poly_w_to_v(12, cb, bb)
    do i = 1, n
      ra = rhoa(i); rb = rhob(i)
      if (ra > MGGA_TOL .and. rb > MGGA_TOL) then
        rho  = ra + rb; z = (ra - rb) / rho
        r13  = rho**(1.0_wp/3.0_wp); r53 = rho * r13 * r13; rs = RS_FACTOR / r13
        stot = max(saa(i) + 2.0_wp*sab(i) + sbb(i), 0.0_wp)
        xt2  = stot / (rho * r53)
        tm08 = CBRT2_2 * (taua(i) + taub(i)) / r53
        call poly_w_01(12, ca, ba, tm08, pa, dpa)
        call poly_w_01(12, cb, bb, tm08, pb, dpb)
        call pw92_eps_01(1, rs, z, ec_lda, de_drs, de_dz)
        call pbe_c_core_01(ideriv, 0, .false., 0, .true., rs, z, xt2, ec_tot, dt1, dt2, dt3, ec_h, dh_drs, dh_dz, dh_dxt2)
        ec    = pa * ec_lda + pb * ec_h
        zk(i) = zk(i) + rho * ec
        if (ideriv > 0) then
          dec_drs  = pa * de_drs + pb * dh_drs
          dec_dz   = pa * de_dz  + pb * dh_dz
          dec_dxt2 = pb * dh_dxt2
          dec_dtm  = dpa * ec_lda + dpb * ec_h
          vb       = ec - (1.0_wp/3.0_wp)*rs*dec_drs - (8.0_wp/3.0_wp)*xt2*dec_dxt2 - (5.0_wp/3.0_wp)*tm08*dec_dtm
          vra(i)   = vra(i) + vb + (1.0_wp - z) * dec_dz
          vrb(i)   = vrb(i) + vb - (1.0_wp + z) * dec_dz
          vs       = dec_dxt2 / r53
          vsaa(i)  = vsaa(i) + vs
          vsab(i)  = vsab(i) + 2.0_wp * vs
          vsbb(i)  = vsbb(i) + vs
          vt_s     = (CBRT2_2 * rho / r53) * dec_dtm
          vta(i)   = vta(i) + vt_s
          vtb(i)   = vtb(i) + vt_s
        end if
      else if (ra > MGGA_TOL) then
        r13 = ra**(1.0_wp/3.0_wp); r53 = ra * r13 * r13; rs = RS_FACTOR / r13
        xt2 = saa(i) / (ra * r53); tm08 = CBRT2_2 * taua(i) / r53
        call poly_w_01(12, ca, ba, tm08, pa, dpa)
        call poly_w_01(12, cb, bb, tm08, pb, dpb)
        call pw92_g_01(1, 2, rs, ec_lda, de_drs)
        call pbe_c_core_01(ideriv, 0, .true., 1, .true., rs, 1.0_wp, xt2, ec_tot, dt1, dt2, dt3, ec_h, dh_drs, dh_dz, dh_dxt2)
        ec    = pa * ec_lda + pb * ec_h
        zk(i) = zk(i) + ra * ec
        if (ideriv > 0) then
          dec_drs  = pa * de_drs + pb * dh_drs
          dec_dxt2 = pb * dh_dxt2
          dec_dtm  = dpa * ec_lda + dpb * ec_h
          vra(i)   = vra(i) + ec - (1.0_wp/3.0_wp)*rs*dec_drs - (8.0_wp/3.0_wp)*xt2*dec_dxt2 - (5.0_wp/3.0_wp)*tm08*dec_dtm
          vsaa(i)  = vsaa(i) + dec_dxt2 / r53
          vta(i)   = vta(i)  + (CBRT2_2 * ra / r53) * dec_dtm
        end if
      else if (rb > MGGA_TOL) then
        r13 = rb**(1.0_wp/3.0_wp); r53 = rb * r13 * r13; rs = RS_FACTOR / r13
        xt2 = sbb(i) / (rb * r53); tm08 = CBRT2_2 * taub(i) / r53
        call poly_w_01(12, ca, ba, tm08, pa, dpa)
        call poly_w_01(12, cb, bb, tm08, pb, dpb)
        call pw92_g_01(1, 2, rs, ec_lda, de_drs)
        call pbe_c_core_01(ideriv, 0, .true., 1, .true., rs, 1.0_wp, xt2, ec_tot, dt1, dt2, dt3, ec_h, dh_drs, dh_dz, dh_dxt2)
        ec    = pa * ec_lda + pb * ec_h
        zk(i) = zk(i) + rb * ec
        if (ideriv > 0) then
          dec_drs  = pa * de_drs + pb * dh_drs
          dec_dxt2 = pb * dh_dxt2
          dec_dtm  = dpa * ec_lda + dpb * ec_h
          vrb(i)   = vrb(i) + ec - (1.0_wp/3.0_wp)*rs*dec_drs - (8.0_wp/3.0_wp)*xt2*dec_dxt2 - (5.0_wp/3.0_wp)*tm08*dec_dtm
          vsbb(i)  = vsbb(i) + dec_dxt2 / r53
          vtb(i)   = vtb(i)  + (CBRT2_2 * rb / r53) * dec_dtm
        end if
      end if
    end do
  end subroutine c_mn15_uks_01

  !-----------------------------------------------------------------------------
  ! eval_c_rks_batch_01: Hoisted batch dispatcher for all 16 closed-shell (RKS)
  !   correlation functionals (ideriv = 0, 1). Adds into (zk, vr, vs, vt).
  !-----------------------------------------------------------------------------
  pure subroutine eval_c_rks_batch_01(c_id, ideriv, n, rho, sig, tau, zk, vr, vs, vt)
    integer,  intent(in)    :: c_id, ideriv, n
    real(wp), intent(in)    :: rho(n), sig(n), tau(n)
    real(wp), intent(inout) :: zk(n), vr(n), vs(n), vt(n)
    select case (c_id)
    case (XC_C_VWN5);    call c_vwn5_rks_01(ideriv, n, rho, zk, vr)
    case (XC_C_P86);     call c_p86_rks_01(ideriv, n, rho, sig, zk, vr, vs)
    case (XC_C_LYP);     call c_lyp_rks_01(ideriv, n, rho, sig, zk, vr, vs)
    case (XC_C_PW91);    call c_pw91_rks_01(ideriv, n, rho, sig, zk, vr, vs)
    case (XC_C_PBE);     call c_pbe_rks_01(ideriv, n, rho, sig, zk, vr, vs)
    case (XC_C_TPSS);    call c_tpss_rks_01(ideriv, 0, n, rho, sig, tau, zk, vr, vs, vt)
    case (XC_C_REVTPSS); call c_tpss_rks_01(ideriv, 1, n, rho, sig, tau, zk, vr, vs, vt)
    case (XC_C_R2SCAN);  call c_r2scan_rks_01(ideriv, n, rho, sig, tau, zk, vr, vs, vt)
    case (XC_C_B97);     call c_b97_rks_01(ideriv, B97_CSS,     B97_CAB,     n, rho, sig, zk, vr, vs)
    case (XC_C_HCTH407); call c_b97_rks_01(ideriv, HCTH407_CSS, HCTH407_CAB, n, rho, sig, zk, vr, vs)
    case (XC_C_WB97XD);  call c_b97_rks_01(ideriv, WB97XD_CSS,  WB97XD_CAB,  n, rho, sig, zk, vr, vs)
    case (XC_C_B97MRV);  call c_b97mv_rks_01(ideriv, 5, B97MV_CSS,  B97MV_NSS,  B97MV_MSS,  &
                                                     5, B97MV_COS,  B97MV_NOS,  B97MV_MOS,  n, rho, sig, tau, zk, vr, vs, vt)
    case (XC_C_WB97MV);  call c_b97mv_rks_01(ideriv, 5, WB97MV_CSS, WB97MV_NSS, WB97MV_MSS, &
                                                     6, WB97MV_COS, WB97MV_NOS, WB97MV_MOS, n, rho, sig, tau, zk, vr, vs, vt)
    case (XC_C_M062X);   call c_m062x_rks_01(ideriv, n, rho, sig, tau, zk, vr, vs, vt)
    case (XC_C_MN15L);   call c_mn15_rks_01(ideriv, MN15L_CA, MN15L_CB, n, rho, sig, tau, zk, vr, vs, vt)
    case (XC_C_MN15);    call c_mn15_rks_01(ideriv, MN15_CA,  MN15_CB,  n, rho, sig, tau, zk, vr, vs, vt)
    end select
  end subroutine eval_c_rks_batch_01

  !-----------------------------------------------------------------------------
  ! eval_c_uks_batch_01: Hoisted batch dispatcher for all 16 open-shell (UKS)
  !   correlation functionals (ideriv = 0, 1). Adds into (zk, vra..vtb).
  !-----------------------------------------------------------------------------
  pure subroutine eval_c_uks_batch_01(c_id, ideriv, n, ra, rb, saa, sab, sbb, ta, tb, &
      zk, vra, vrb, vsaa, vsab, vsbb, vta, vtb)
    integer,  intent(in)    :: c_id, ideriv, n
    real(wp), intent(in)    :: ra(n), rb(n), saa(n), sab(n), sbb(n), ta(n), tb(n)
    real(wp), intent(inout) :: zk(n), vra(n), vrb(n), vsaa(n), vsab(n), vsbb(n), vta(n), vtb(n)
    select case (c_id)
    case (XC_C_VWN5);    call c_vwn5_uks_01(ideriv, n, ra, rb, zk, vra, vrb)
    case (XC_C_P86);     call c_p86_uks_01(ideriv, n, ra, rb, saa, sab, sbb, zk, vra, vrb, vsaa, vsab, vsbb)
    case (XC_C_LYP);     call c_lyp_uks_01(ideriv, n, ra, rb, saa, sab, sbb, zk, vra, vrb, vsaa, vsab, vsbb)
    case (XC_C_PW91);    call c_pw91_uks_01(ideriv, n, ra, rb, saa, sab, sbb, zk, vra, vrb, vsaa, vsab, vsbb)
    case (XC_C_PBE);     call c_pbe_uks_01(ideriv, n, ra, rb, saa, sab, sbb, zk, vra, vrb, vsaa, vsab, vsbb)
    case (XC_C_TPSS);    call c_tpss_uks_01(ideriv, 0, n, ra, rb, saa, sab, sbb, ta, tb, zk, vra, vrb, vsaa, vsab, vsbb, vta, vtb)
    case (XC_C_REVTPSS); call c_tpss_uks_01(ideriv, 1, n, ra, rb, saa, sab, sbb, ta, tb, zk, vra, vrb, vsaa, vsab, vsbb, vta, vtb)
    case (XC_C_R2SCAN);  call c_r2scan_uks_01(ideriv, n, ra, rb, saa, sab, sbb, ta, tb, zk, vra, vrb, vsaa, vsab, vsbb, vta, vtb)
    case (XC_C_B97);     call c_b97_uks_01(ideriv, B97_CSS,     B97_CAB,     n, ra, rb, saa, sbb, zk, vra, vrb, vsaa, vsbb)
    case (XC_C_HCTH407); call c_b97_uks_01(ideriv, HCTH407_CSS, HCTH407_CAB, n, ra, rb, saa, sbb, zk, vra, vrb, vsaa, vsbb)
    case (XC_C_WB97XD);  call c_b97_uks_01(ideriv, WB97XD_CSS,  WB97XD_CAB,  n, ra, rb, saa, sbb, zk, vra, vrb, vsaa, vsbb)
    case (XC_C_B97MRV);  call c_b97mv_uks_01(ideriv, 5, B97MV_CSS,  B97MV_NSS,  B97MV_MSS,  &
                                                     5, B97MV_COS,  B97MV_NOS,  B97MV_MOS,  &
                                                     n, ra, rb, saa, sbb, ta, tb, zk, vra, vrb, vsaa, vsbb, vta, vtb)
    case (XC_C_WB97MV);  call c_b97mv_uks_01(ideriv, 5, WB97MV_CSS, WB97MV_NSS, WB97MV_MSS, &
                                                     6, WB97MV_COS, WB97MV_NOS, WB97MV_MOS, &
                                                     n, ra, rb, saa, sbb, ta, tb, zk, vra, vrb, vsaa, vsbb, vta, vtb)
    case (XC_C_M062X);   call c_m062x_uks_01(ideriv, n, ra, rb, saa, sbb, ta, tb, zk, vra, vrb, vsaa, vsbb, vta, vtb)
    case (XC_C_MN15L);   call c_mn15_uks_01(ideriv, MN15L_CA, MN15L_CB, n, ra, rb, saa, sab, sbb, ta, tb, &
                                            zk, vra, vrb, vsaa, vsab, vsbb, vta, vtb)
    case (XC_C_MN15);    call c_mn15_uks_01(ideriv, MN15_CA,  MN15_CB,  n, ra, rb, saa, sab, sbb, ta, tb, &
                                            zk, vra, vrb, vsaa, vsab, vsbb, vta, vtb)
    end select
  end subroutine eval_c_uks_batch_01

  !=============================================================================
  ! Section 9: Compact 2nd-Order AD (j3) Exchange & Const-z Correlation (ideriv=2)
  !=============================================================================
  !-----------------------------------------------------------------------------
  ! j3_eval_x_spin: Compact 2nd-order AD single-spin exchange evaluator
  !   f_x^spin(rhos, sigs, taus) for all 15 exchange functionals (used strictly
  !   when ideriv = 2; ideriv = 0, 1 use the fast flat vectorized kernels above).
  !-----------------------------------------------------------------------------
  pure type(j3) function j3_eval_x_spin(x_id, rhos_in, sigs_in, taus_in) result(fx)
    integer, intent(in)  :: x_id
    real(wp), intent(in) :: rhos_in, sigs_in, taus_in
    type(j3) :: rhos, sigs, taus, r13, r43, r53, r83, x2, p, t, lda_e, F_x
    type(j3) :: ash, att_a, att_f, z, alpha, qb_sat, qb, zproot, zpow, num, den, fx_t
    type(j3) :: xr2, h1x, fa, gx, ux, vx, v_w
    type(j3) :: p1, p2, p3, p4, p5, p6, p7, p8, p9, p10
    real(wp) :: tol, b_p, c_p, e_p, kap_p, mu_p, ff(0:7), cn, c2_r2, c_mn(40)
    integer :: if_exp, k

    if (DFTxc_is_mgga(x_id)) then
      tol = MGGA_TOL
    else
      tol = DENS_TOL
    end if
    if (rhos_in <= tol) then
      fx = j3_const(0.0_wp)
      return
    end if

    rhos  = j3_var(rhos_in, 1)
    sigs  = j3_var(max(sigs_in, 0.0_wp), 2)
    taus  = j3_var(max(taus_in, 0.0_wp), 3)
    r13   = j3_pow(rhos, 1.0_wp/3.0_wp)
    r43   = r13 * rhos
    lda_e = (-X_FACTOR_C) * r43

    if (x_id == XC_X_LDA) then
      fx = lda_e
      return
    end if

    r83 = r43 * r43
    x2  = sigs / r83
    p   = X2S2 * x2

    select case (x_id)
    case (XC_X_B88)
      ash = j3_x_asinh_cx(1.0_wp, x2)
      F_x = 1.0_wp + ((0.0042_wp / X_FACTOR_C) * x2) / (1.0_wp + (6.0_wp * 0.0042_wp) * ash)
      fx  = lda_e * F_x

    case (XC_X_PBE)
      F_x = 1.0_wp + (KAPPA_PBE * MU_PBE * p) / (KAPPA_PBE + MU_PBE * p)
      fx  = lda_e * F_x

    case (XC_X_PW91)
      ash = j3_x_asinh_cx(7.7956_wp, p)
      num = 1.0_wp + 0.19645_wp*ash + (0.2743_wp - 0.1508_wp*j3_exp(-100.0_wp*p))*p
      den = 1.0_wp + 0.19645_wp*ash + 0.004_wp*(p*p)
      fx  = lda_e * (num / den)

    case (XC_X_B97)
      fx = lda_e * j3_b97_g(0.004_wp, B97_CX, x2)

    case (XC_X_HCTH407)
      fx = lda_e * j3_b97_g(0.004_wp, HCTH407_CX, x2)

    case (XC_X_WB97XD)
      att_a = (WB97XD_OMEGA / (2.0_wp * (6.0_wp * PI * PI)**(1.0_wp/3.0_wp))) / r13
      att_f = j3_attenuation_erf(att_a)
      fx    = lda_e * att_f * j3_b97_g(0.004_wp, WB97XD_CX, x2)

    case (XC_X_TPSS, XC_X_REVTPSS)
      if (x_id == XC_X_TPSS) then
        b_p = TPSS_X_B; c_p = TPSS_X_C; e_p = TPSS_X_E
        kap_p = TPSS_X_KAPPA; mu_p = TPSS_X_MU; if_exp = 2
      else
        b_p = REVTPSS_X_B; c_p = REVTPSS_X_C; e_p = REVTPSS_X_E
        kap_p = REVTPSS_X_KAPPA; mu_p = REVTPSS_X_MU; if_exp = 3
      end if
      if (taus_in < TAU_FLOOR) taus = j3_var(TAU_FLOOR, 3)
      r53   = r43 * r13
      t     = taus / r53
      z     = x2 / (8.0_wp * t)
      alpha = (t - 0.125_wp * x2) / K_FACTOR_C
      if (alpha%v <= 1.0_wp) then
        qb_sat = (alpha - 1.0_wp) / j3_sqrt(1.0_wp + b_p * alpha * (alpha - 1.0_wp))
      else
        qb_sat = (1.0_wp - 1.0_wp/alpha) / j3_sqrt(1.0_wp/(alpha*alpha) + b_p*(1.0_wp - 1.0_wp/alpha))
      end if
      qb     = 0.45_wp * qb_sat + (2.0_wp/3.0_wp) * p
      zproot = p * j3_sqrt(0.5_wp * ((9.0_wp / (1600.0_wp * X2S2 * X2S2)) / (t * t) + 1.0_wp))
      zpow   = z**if_exp
      num    = (MU_GE + c_p * zpow / ((1.0_wp + z*z)**2)) * p &
             + (146.0_wp/2025.0_wp) * (qb * qb) &
             - (73.0_wp/405.0_wp) * (qb * zproot) &
             + (MU_GE * MU_GE / kap_p) * (p * p) &
             + (2.0_wp * sqrt(e_p) * MU_GE * 0.36_wp) * (z * z) &
             + (e_p * mu_p) * (p**3)
      den    = (1.0_wp + sqrt(e_p) * p)**2
      fx_t   = num / den
      F_x    = 1.0_wp + kap_p - (kap_p * kap_p) / (kap_p + fx_t)
      fx     = lda_e * F_x

    case (XC_X_R2SCAN)
      r53   = r43 * r13
      t     = taus / r53
      alpha = (t - 0.125_wp * x2) / (K_FACTOR_C + (R2SCAN_ETA * 0.125_wp) * x2)
      call r2scan_poly_coeffs(R2SCAN_C1X, R2SCAN_C2X, R2SCAN_DX, ff)
      cn    = 20.0_wp/27.0_wp + (5.0_wp/3.0_wp)*R2SCAN_ETA
      c2_r2 = 0.0_wp
      do k = 1, 7
        c2_r2 = c2_r2 + real(k, wp) * ff(k)
      end do
      c2_r2 = -c2_r2 * (1.0_wp - SCAN_H0X)
      xr2   = ((cn * c2_r2) * j3_exp(-(p*p) / (R2SCAN_DP2**4)) + MU_GE) * p
      h1x   = 1.0_wp + (R2SCAN_K1 * xr2) / (R2SCAN_K1 + xr2)
      fa    = j3_r2scan_f_alpha(alpha, R2SCAN_C1X, R2SCAN_C2X, R2SCAN_DX, ff)
      gx    = j3_scan_gx(p)
      F_x   = (h1x + fa * (SCAN_H0X - h1x)) * gx
      fx    = lda_e * F_x

    case (XC_X_B97MRV)
      r53 = r43 * r13
      t   = taus / r53
      v_w = (2.0_wp * K_FACTOR_C) / (K_FACTOR_C + t)
      F_x = j3_b97mv_g(0.004_wp, 5, B97MV_CX, B97MV_NX, B97MV_MX, x2, v_w)
      fx  = lda_e * F_x

    case (XC_X_WB97MV)
      r53   = r43 * r13
      t     = taus / r53
      v_w   = (2.0_wp * K_FACTOR_C) / (K_FACTOR_C + t)
      att_a = (WB97MV_OMEGA / (2.0_wp * (6.0_wp * PI * PI)**(1.0_wp/3.0_wp))) / r13
      att_f = j3_attenuation_erf(att_a)
      F_x   = j3_b97mv_g(0.004_wp, 3, WB97MV_CX, WB97MV_NX, WB97MV_MX, x2, v_w)
      fx    = lda_e * att_f * F_x

    case (XC_X_M062X)
      r53 = r43 * r13
      t   = taus / r53
      F_x = (1.0_wp + (KAPPA_PBE * MU_PBE * p) / (KAPPA_PBE + MU_PBE * p)) * j3_poly_w(12, M062X_XA, t)
      fx  = lda_e * F_x

    case (XC_X_MN15L, XC_X_MN15)
      if (x_id == XC_X_MN15L) then
        c_mn = MN15L_XC
      else
        c_mn = MN15_XC
      end if
      r53 = r43 * r13
      t   = taus / r53
      ux  = j3_b97_u(0.004_wp, x2)
      vx  = (2.5_wp * r13) / (2.5_wp * r13 + 1.0_wp)
      p1  = j3_poly_w(6, c_mn(1:6),   t)
      p2  = j3_poly_w(5, c_mn(7:11),  t)
      p3  = j3_poly_w(4, c_mn(12:15), t)
      p4  = j3_poly_w(3, c_mn(16:18), t)
      p5  = j3_poly_w(5, c_mn(19:23), t)
      p6  = j3_poly_w(4, c_mn(24:27), t)
      p7  = j3_poly_w(3, c_mn(28:30), t)
      p8  = j3_poly_w(4, c_mn(31:34), t)
      p9  = j3_poly_w(3, c_mn(35:37), t)
      p10 = j3_poly_w(3, c_mn(38:40), t)
      F_x = (p1 + ux*(p2 + ux*(p3 + ux*p4))) &
          + vx*((p5 + ux*(p6 + ux*p7)) + vx*((p8 + ux*p9) + vx*p10))
      fx  = lda_e * F_x

    case default
      fx = j3_const(0.0_wp)
    end select
  end function j3_eval_x_spin


  !=============================================================================
  !--- 3-Variable AD (j3) Correlation Building Blocks & Const-z Kernels (ideriv=2) ---
  !   Handles both closed-shell RKS (ipol = 0: rho_a=rho_b=rho/2, zeta=0)
  !   and single-spin fully polarized limit (ipol = 1: rho_b=0, zeta=1).
  !=============================================================================
  !-----------------------------------------------------------------------------
  ! j3_pw92_g: 2nd-order j3 AD Perdew-Wang 1992 auxiliary function G(rs) (ideriv=2).
  !-----------------------------------------------------------------------------
  pure type(j3) function j3_pw92_g(imod, k, rs) result(g)
    integer, intent(in)  :: imod, k
    type(j3), intent(in) :: rs
    real(wp) :: a
    type(j3) :: sq, q
    if (imod == 0) then
      a = PW92_A0(k)
    else
      a = PW92_A1(k)
    end if
    sq = j3_sqrt(rs)
    q  = sq*(PW92_B1(k) + sq*(PW92_B2(k) + sq*(PW92_B3(k) + sq*PW92_B4(k))))
    g  = (-2.0_wp * a) * (1.0_wp + PW92_AL(k) * rs) * j3_log1p(1.0_wp / ((2.0_wp * a) * q))
  end function j3_pw92_g

  !-----------------------------------------------------------------------------
  ! j3_pw92_dg_drs: 2nd-order j3 AD derivative dG/drs of PW92 (for r2SCAN ideriv=2).
  !-----------------------------------------------------------------------------
  pure type(j3) function j3_pw92_dg_drs(imod, k, rs) result(dg)
    integer, intent(in)  :: imod, k
    type(j3), intent(in) :: rs
    real(wp) :: a
    type(j3) :: sq, q, dq
    if (imod == 0) then
      a = PW92_A0(k)
    else
      a = PW92_A1(k)
    end if
    sq = j3_sqrt(rs)
    q  = sq*(PW92_B1(k) + sq*(PW92_B2(k) + sq*(PW92_B3(k) + sq*PW92_B4(k))))
    dq = (0.5_wp*PW92_B1(k))/sq + PW92_B2(k) + (1.5_wp*PW92_B3(k))*sq + (2.0_wp*PW92_B4(k))*rs
    dg = (-2.0_wp*a*PW92_AL(k)) * j3_log1p(1.0_wp / ((2.0_wp*a)*q)) &
       + (2.0_wp*a) * (1.0_wp + PW92_AL(k)*rs) * dq / (q * (1.0_wp + (2.0_wp*a)*q))
  end function j3_pw92_dg_drs

  !-----------------------------------------------------------------------------
  ! j3_vwn5_aux: 2nd-order j3 AD VWN5 LDA correlation auxiliary function (ideriv=2).
  !-----------------------------------------------------------------------------
  pure type(j3) function j3_vwn5_aux(k, rs) result(val)
    integer, intent(in)  :: k
    type(j3), intent(in) :: rs
    real(wp) :: b, c, x0, q, f1, f2, f3
    type(j3) :: x, fx, lrs, lx0, xm
    b  = VWN_B(k); c = VWN_C(k); x0 = VWN_X0(k)
    x  = j3_sqrt(rs)
    fx = rs + b*x + c
    q  = sqrt(4.0_wp*c - b*b)
    f1 = 2.0_wp*b / q
    f2 = b*x0 / (x0*x0 + b*x0 + c)
    f3 = 2.0_wp*(2.0_wp*x0 + b) / q
    if (2.0_wp*rs%v >= fx%v) then
      lrs = j3_log1p((-b*x - c) / fx)
    else
      lrs = j3_log(rs / fx)
    end if
    xm = (x - x0)**2
    if (2.0_wp*xm%v >= fx%v) then
      lx0 = j3_log1p((xm - fx) / fx)
    else
      lx0 = j3_log(xm / fx)
    end if
    val = VWN_A(k) * (lrs + (f1 - f2*f3)*j3_atan(q / (2.0_wp*x + b)) - f2*lx0)
  end function j3_vwn5_aux

  !-----------------------------------------------------------------------------
  ! j3_pz81_eps: 2nd-order j3 AD Perdew-Zunger 1981 LDA correlation (for P86 ideriv=2).
  !-----------------------------------------------------------------------------
  pure type(j3) function j3_pz81_eps(k, rs) result(ec)
    integer, intent(in)  :: k ! 1 = unpolarized, 2 = polarized
    type(j3), intent(in) :: rs
    type(j3) :: sq, lrs
    if (rs%v >= 1.0_wp) then
      sq = j3_sqrt(rs)
      ec = PZ_GAM(k) / (1.0_wp + PZ_B1(k)*sq + PZ_B2(k)*rs)
    else
      lrs = j3_log(rs)
      ec  = PZ_A(k)*lrs + PZ_B(k) + PZ_C(k)*rs*lrs + PZ_D(k)*rs
    end if
  end function j3_pz81_eps

  !-----------------------------------------------------------------------------
  ! j3_pbe_c_constz: 2nd-order j3 AD PBE / revTPSS correlation per electron at
  !   fixed spin polarization (ipol=0: RKS z=0; ipol=1: fully polarized z=1; ideriv=2).
  !-----------------------------------------------------------------------------
  pure subroutine j3_pbe_c_constz(irev, ipol, rs, xt2, ec_tot, ec_h)
    integer, intent(in)   :: irev, ipol
    type(j3), intent(in)  :: rs, xt2
    type(j3), intent(out) :: ec_tot, ec_h
    real(wp) :: phi, phi3
    type(j3) :: t2, beta_v, ec_lda, u, A_v, y, g_term
    if (ipol == 0) then
      phi = 1.0_wp; phi3 = 1.0_wp
      ec_lda = j3_pw92_g(1, 1, rs)
    else
      phi = 1.0_wp / CBRT2; phi3 = 0.5_wp
      ec_lda = j3_pw92_g(1, 2, rs)
    end if
    t2 = xt2 / ((16.0_wp * CBRT2_2 * phi * phi) * rs)
    if (irev == 0) then
      beta_v = j3_const(BETA_PBE)
    else
      beta_v = BETA_PBE * (1.0_wp + 0.1_wp * rs) / (1.0_wp + 0.1778_wp * rs)
    end if
    u = (-1.0_wp / (GAMMA_PBE * phi3)) * ec_lda
    if (u%v > 500.0_wp) then
      ec_h   = (GAMMA_PBE * phi3) * j3_log1p((beta_v / GAMMA_PBE) * t2)
      ec_tot = ec_lda + ec_h
    else
      A_v = (beta_v / GAMMA_PBE) / j3_expm1(u)
      y   = A_v * t2
      if (y%v > 1.0e100_wp) then
        ec_tot = j3_const(0.0_wp)
        ec_h   = -ec_lda
      else
        ec_tot = (GAMMA_PBE * phi3) * j3_log1p(j3_expm1(-u) / (1.0_wp + y + y*y))
        if (y%v < 1.0e6_wp) then
          g_term = (beta_v / GAMMA_PBE) * t2 * (1.0_wp + y) / (1.0_wp + y + y*y)
          ec_h   = (GAMMA_PBE * phi3) * j3_log1p(g_term)
        else
          ec_h = ec_tot - ec_lda
        end if
      end if
    end if
  end subroutine j3_pbe_c_constz

  !-----------------------------------------------------------------------------
  ! j3_eval_c_constz: Compact 2nd-order j3 AD correlation evaluator for all 16
  !   correlation functionals at fixed polarization (RKS z=0 or single-spin z=1),
  !   used strictly when ideriv = 2.
  !-----------------------------------------------------------------------------
  pure type(j3) function j3_eval_c_constz(c_id, ipol, rho_in, sig_in, tau_in) result(fc)
    integer, intent(in)  :: c_id, ipol ! ipol=0 (RKS zeta=0), ipol=1 (single-spin zeta=1)
    real(wp), intent(in) :: rho_in, sig_in, tau_in
    type(j3) :: rho, sig, tau, r13, r83, rs, xt2, s2, t2
    type(j3) :: ec_lda, ec_h, ec_tot, c_p86, x1sq, mphi_p86
    type(j3) :: om, del, tmp1, tmp2, tmp3
    type(j3) :: u, A_v, y, cxc, h1
    type(j3) :: rs_s, xs2, ts, vs, d_s, dc_s, fc_par, fc_perp
    type(j3) :: aux, e_spin, e_tmp, par_def, f0
    type(j3) :: elda0, elsda0, elsda1, delda0, delsda0, delsda1, epbe, b_rs
    type(j3) :: y_r2, dy, om_g, h1_r2, ec1, om_ginf, h0_r2, ec0, alpha, fa, tm08
    real(wp) :: tol, phi, phi3, fzk, gc, dz_p86, nu, beta_pw, c1, c2, h_a1, cf
    real(wp) :: c0_val, ff(0:7), dfc2, ca(12), cb(12)
    integer  :: irev, k

    if (DFTxc_is_mgga(c_id)) then
      tol = MGGA_TOL
    else
      tol = DENS_TOL
    end if
    if (rho_in <= tol) then
      fc = j3_const(0.0_wp)
      return
    end if

    rho = j3_var(rho_in, 1)
    sig = j3_var(max(sig_in, 0.0_wp), 2)
    tau = j3_var(max(tau_in, 0.0_wp), 3)
    r13 = j3_pow(rho, 1.0_wp/3.0_wp)
    rs  = RS_FACTOR / r13
    r83 = (rho * rho) * (r13 * r13)
    xt2 = sig / r83

    if (ipol == 0) then
      phi = 1.0_wp; phi3 = 1.0_wp; fzk = 1.0_wp; gc = 1.0_wp; dz_p86 = 1.0_wp
    else
      phi = 1.0_wp / CBRT2; phi3 = 0.5_wp; fzk = CBRT2_2; gc = 0.0_wp; dz_p86 = CBRT2
    end if

    select case (c_id)
    case (XC_C_VWN5)
      if (ipol == 0) then
        fc = rho * j3_vwn5_aux(1, rs)
      else
        fc = rho * j3_vwn5_aux(2, rs)
      end if

    case (XC_C_P86)
      ec_lda = j3_pz81_eps(ipol + 1, rs)
      if (sig_in <= 1.0e-40_wp) then
        fc = rho * ec_lda
      else
        c_p86    = 0.001667_wp + (0.002568_wp + 0.023266_wp*rs + 7.389e-6_wp*(rs*rs)) / &
                   (1.0_wp + 8.723_wp*rs + 0.472_wp*(rs*rs) + 0.07389_wp*(rs**3))
        x1sq     = (RS_FACTOR * xt2) / rs
        mphi_p86 = (0.19195_wp * 0.004235_wp) * j3_sqrt(x1sq) / c_p86
        fc       = rho * (ec_lda + (x1sq * j3_exp(-mphi_p86) * c_p86) / dz_p86)
      end if

    case (XC_C_LYP)
      if (ipol == 1) then
        fc = j3_const(0.0_wp)
      else
        om   = j3_exp(-0.2533_wp / r13) / (1.0_wp + 0.349_wp / r13) / ((rho**3) * r13 * r13)
        del  = 0.2533_wp / r13 + (0.349_wp / r13) / (1.0_wp + 0.349_wp / r13)
        cf   = 0.3_wp * (3.0_wp * PI * PI)**(2.0_wp/3.0_wp)
        tmp1 = -0.04918_wp * rho / (1.0_wp + 0.349_wp / r13)
        tmp2 = 0.25_wp * (rho*rho) * ( (4.0_wp*cf)*(r83) &
             + (47.0_wp/18.0_wp - (7.0_wp/18.0_wp)*del)*sig &
             - 0.5_wp*(2.5_wp - del/18.0_wp)*sig &
             - 0.25_wp*((del - 11.0_wp)/9.0_wp)*sig )
        tmp3 = (-2.0_wp/3.0_wp + 2.0_wp*(2.0_wp/3.0_wp - 0.25_wp)*0.25_wp) * (rho*rho) * sig
        fc   = tmp1 - (0.04918_wp * 0.132_wp) * om * (tmp2 + tmp3)
      end if

    case (XC_C_PW91)
      nu      = (16.0_wp / PI) * (3.0_wp * PI * PI)**(1.0_wp/3.0_wp)
      beta_pw = nu * 0.004235_wp
      c1      = beta_pw * beta_pw / 0.18_wp
      c2      = 0.18_wp / beta_pw
      t2      = xt2 / ((16.0_wp * CBRT2_2 * phi * phi) * rs)
      ec_lda  = j3_pw92_g(0, ipol + 1, rs)
      u       = (-1.0_wp / (c1 * phi3)) * ec_lda
      if (u%v > 500.0_wp) then
        ec_tot = ec_lda + (c1 * phi3) * j3_log1p(c2 * t2)
      else
        A_v = c2 / j3_expm1(u)
        y   = A_v * t2
        if (y%v > 1.0e100_wp) then
          ec_tot = j3_const(0.0_wp)
        else
          ec_tot = (c1 * phi3) * j3_log1p(j3_expm1(-u) / (1.0_wp + y + y*y))
        end if
      end if
      cxc  = (2.568_wp + 23.266_wp*rs + 0.007389_wp*(rs*rs)) / &
             (1000.0_wp*(1.0_wp + 8.723_wp*rs + 0.472_wp*(rs*rs) + 0.07389_wp*(rs**3)))
      h_a1 = -100.0_wp * (4.0_wp/PI) * (4.0_wp/(9.0_wp*PI))**(1.0_wp/3.0_wp)
      h1   = (nu * phi3) * (cxc - 2.568e-3_wp + 3.0_wp*0.001667_wp/7.0_wp) * t2 * j3_exp((h_a1*phi3*phi)*rs*t2)
      fc   = rho * (ec_tot + h1)

    case (XC_C_PBE)
      call j3_pbe_c_constz(0, ipol, rs, xt2, ec_tot, ec_h)
      fc = rho * ec_tot

    case (XC_C_TPSS, XC_C_REVTPSS)
      if (c_id == XC_C_TPSS) then
        irev = 0
        if (ipol == 0) then; c0_val = TPSS_C_C0(1); else; c0_val = sum(TPSS_C_C0); end if
      else
        irev = 1
        if (ipol == 0) then; c0_val = REVTPSS_C_C0(1); else; c0_val = sum(REVTPSS_C_C0); end if
      end if
      if (tau_in < TAU_FLOOR) tau = j3_var(TAU_FLOOR, 3)
      call j3_pbe_c_constz(irev, ipol, rs, xt2, ec_tot, ec_h)
      aux = sig / (8.0_wp * rho * tau)
      if (aux%v >= 1.0_wp) aux = j3_const(1.0_wp)
      if (ipol == 1) then
        par_def = j3_const(0.0_wp)
      else
        rs_s = CBRT2 * rs
        xs2  = (0.25_wp * (2.0_wp**(8.0_wp/3.0_wp))) * xt2
        call j3_pbe_c_constz(irev, 1, rs_s, xs2, e_spin, e_tmp)
        if (ec_tot%v < e_spin%v) then
          par_def = ec_tot - e_spin
        else
          par_def = j3_const(0.0_wp)
        end if
      end if
      f0 = ec_tot*(1.0_wp - aux*aux) + (1.0_wp + c0_val)*(aux*aux)*par_def
      fc = rho * f0 * (1.0_wp + TPSS_C_D * f0 * (aux**3))

    case (XC_C_R2SCAN)
      call r2scan_poly_coeffs(R2SCAN_C1C, R2SCAN_C2C, R2SCAN_DC, ff)
      dfc2 = 0.0_wp
      do k = 1, 7
        dfc2 = dfc2 + real(k, wp) * ff(k)
      end do
      s2     = XT2S2 * xt2
      t2     = xt2 / ((16.0_wp * CBRT2_2 * phi * phi) * rs)
      elda0  = (-SCAN_B1C) / (1.0_wp + SCAN_B2C*j3_sqrt(rs) + SCAN_B3C*rs)
      elsda0 = gc * elda0
      elsda1 = j3_pw92_g(1, ipol + 1, rs)
      delda0 = SCAN_B1C * ((0.5_wp*SCAN_B2C)/j3_sqrt(rs) + SCAN_B3C) / &
               ((1.0_wp + SCAN_B2C*j3_sqrt(rs) + SCAN_B3C*rs)**2)
      delsda0 = gc * delda0
      delsda1 = j3_pw92_dg_drs(1, ipol + 1, rs)
      epbe    = j3_expm1((-1.0_wp / (GAMMA_PBE * phi3)) * elsda1)
      b_rs    = BETA_PBE * (1.0_wp + 0.1_wp * rs) / (1.0_wp + 0.1778_wp * rs)
      y_r2    = (b_rs * t2) / (GAMMA_PBE * epbe)
      dy      = (dfc2 / (27.0_wp * GAMMA_PBE * fzk * phi3)) * &
                (20.0_wp*rs*(delsda0 - delsda1) - 45.0_wp*R2SCAN_ETA*(elsda0 - elsda1)) * &
                s2 * j3_exp(-(s2*s2) / (R2SCAN_DP2**4)) / epbe
      om_g    = -j3_expm1(-0.25_wp * j3_log1p(4.0_wp * (y_r2 - dy)))
      h1_r2   = (GAMMA_PBE * phi3) * j3_log1p(epbe * om_g)
      ec1     = elsda1 + h1_r2
      if (ipol == 0) then
        om_ginf = -j3_expm1(-0.25_wp * j3_log1p((4.0_wp * SCAN_CHI_INF) * s2))
        h0_r2   = SCAN_B1C * j3_log1p(j3_expm1((-1.0_wp / SCAN_B1C) * elda0) * om_ginf)
        ec0     = elda0 + h0_r2
      else
        ec0     = j3_const(0.0_wp)
      end if
      alpha = (tau - sig/(8.0_wp*rho)) / &
              (((K_FACTOR_C / CBRT2_2) * fzk) * (rho * r13 * r13) + (R2SCAN_ETA / 8.0_wp) * (sig / rho))
      fa    = j3_r2scan_f_alpha(alpha, R2SCAN_C1C, R2SCAN_C2C, R2SCAN_DC, ff)
      fc    = rho * (ec1 + fa * (ec0 - ec1))

    case (XC_C_B97, XC_C_HCTH407, XC_C_WB97XD)
      if (ipol == 0) then
        rs_s    = CBRT2 * rs
        xs2     = (0.25_wp * (2.0_wp**(8.0_wp/3.0_wp))) * xt2
        fc_par  = rho * j3_pw92_g(0, 2, rs_s)
        fc_perp = rho * (j3_pw92_g(0, 1, rs) - j3_pw92_g(0, 2, rs_s))
        if (c_id == XC_C_B97)     fc = fc_par*j3_b97_g(0.2_wp, B97_CSS, xs2)     + fc_perp*j3_b97_g(0.006_wp, B97_CAB, xs2)
        if (c_id == XC_C_HCTH407) fc = fc_par*j3_b97_g(0.2_wp, HCTH407_CSS, xs2) + fc_perp*j3_b97_g(0.006_wp, HCTH407_CAB, xs2)
        if (c_id == XC_C_WB97XD)  fc = fc_par*j3_b97_g(0.2_wp, WB97XD_CSS, xs2)  + fc_perp*j3_b97_g(0.006_wp, WB97XD_CAB, xs2)
      else
        fc_par = rho * j3_pw92_g(0, 2, rs)
        if (c_id == XC_C_B97)     fc = fc_par * j3_b97_g(0.2_wp, B97_CSS, xt2)
        if (c_id == XC_C_HCTH407) fc = fc_par * j3_b97_g(0.2_wp, HCTH407_CSS, xt2)
        if (c_id == XC_C_WB97XD)  fc = fc_par * j3_b97_g(0.2_wp, WB97XD_CSS, xt2)
      end if

    case (XC_C_B97MRV, XC_C_WB97MV)
      if (ipol == 0) then
        rs_s    = CBRT2 * rs
        xs2     = (0.25_wp * (2.0_wp**(8.0_wp/3.0_wp))) * xt2
        ts      = CBRT2_2 * tau / (rho * r13 * r13)
        vs      = (2.0_wp * K_FACTOR_C) / (K_FACTOR_C + ts)
        fc_par  = rho * j3_pw92_g(1, 2, rs_s)
        fc_perp = rho * (j3_pw92_g(1, 1, rs) - j3_pw92_g(1, 2, rs_s))
        if (c_id == XC_C_B97MRV) then
          fc = fc_par  * j3_b97mv_g(0.2_wp,   5, B97MV_CSS, B97MV_NSS, B97MV_MSS, xs2, vs) &
             + fc_perp * j3_b97mv_g(0.006_wp, 5, B97MV_COS, B97MV_NOS, B97MV_MOS, xs2, vs)
        else
          fc = fc_par  * j3_b97mv_g(0.2_wp,   5, WB97MV_CSS, WB97MV_NSS, WB97MV_MSS, xs2, vs) &
             + fc_perp * j3_b97mv_g(0.006_wp, 6, WB97MV_COS, WB97MV_NOS, WB97MV_MOS, xs2, vs)
        end if
      else
        ts     = tau / (rho * r13 * r13)
        vs     = (2.0_wp * K_FACTOR_C) / (K_FACTOR_C + ts)
        fc_par = rho * j3_pw92_g(1, 2, rs)
        if (c_id == XC_C_B97MRV) then
          fc = fc_par * j3_b97mv_g(0.2_wp, 5, B97MV_CSS, B97MV_NSS, B97MV_MSS, xt2, vs)
        else
          fc = fc_par * j3_b97mv_g(0.2_wp, 5, WB97MV_CSS, WB97MV_NSS, WB97MV_MSS, xt2, vs)
        end if
      end if

    case (XC_C_M062X)
      if (tau_in < TAU_FLOOR) tau = j3_var(TAU_FLOOR, 3)
      if (ipol == 0) then
        rs_s    = CBRT2 * rs
        xs2     = (0.25_wp * (2.0_wp**(8.0_wp/3.0_wp))) * xt2
        ts      = CBRT2_2 * tau / (rho * r13 * r13)
        d_s     = (8.0_wp*ts - xs2) / (8.0_wp*ts)
        if (ts%v > 1.0e-8_wp) then
          dc_s = j3_const(1.0_wp)
        else
          dc_s = -j3_expm1((-4.0_wp / (M062X_FERMI_D_CNST**2)) * (ts*ts))
        end if
        fc_par  = rho * j3_pw92_g(1, 2, rs_s) * ( &
                  j3_b97_g(M062X_GAMMA_SS, M062X_CSS, xs2) * d_s * dc_s &
                + j3_gvt4(M062X_ALPHA_SS, M062X_DSS, xs2, 2.0_wp*(ts - K_FACTOR_C)) * d_s )
        fc_perp = rho * (j3_pw92_g(1, 1, rs) - j3_pw92_g(1, 2, rs_s)) * ( &
                  j3_b97_g(M062X_GAMMA_AB, M062X_CAB, 2.0_wp*xs2) &
                + j3_gvt4(M062X_ALPHA_AB, M062X_DAB, 2.0_wp*xs2, 4.0_wp*(ts - K_FACTOR_C)) )
        fc = fc_par + fc_perp
      else
        ts  = tau / (rho * r13 * r13)
        d_s = (8.0_wp*ts - xt2) / (8.0_wp*ts)
        if (ts%v > 1.0e-8_wp) then
          dc_s = j3_const(1.0_wp)
        else
          dc_s = -j3_expm1((-4.0_wp / (M062X_FERMI_D_CNST**2)) * (ts*ts))
        end if
        fc = rho * j3_pw92_g(1, 2, rs) * ( &
             j3_b97_g(M062X_GAMMA_SS, M062X_CSS, xt2) * d_s * dc_s &
           + j3_gvt4(M062X_ALPHA_SS, M062X_DSS, xt2, 2.0_wp*(ts - K_FACTOR_C)) * d_s )
      end if

    case (XC_C_MN15L, XC_C_MN15)
      if (c_id == XC_C_MN15L) then
        ca = MN15L_CA; cb = MN15L_CB
      else
        ca = MN15_CA;  cb = MN15_CB
      end if
      tm08   = CBRT2_2 * tau / (rho * r13 * r13)
      ec_lda = j3_pw92_g(1, ipol + 1, rs)
      call j3_pbe_c_constz(0, ipol, rs, xt2, ec_tot, ec_h)
      fc = rho * (j3_poly_w(12, ca, tm08) * ec_lda + j3_poly_w(12, cb, tm08) * ec_h)

    case default
      fc = j3_const(0.0_wp)
    end select
  end function j3_eval_c_constz

  !=============================================================================
  ! Section 10: 7-Variable AD (j7) UKS Correlation Building Blocks & Kernels
  !   Variable order: 1=rhoa, 2=rhob, 3=sigmaaa, 4=sigmaab, 5=sigmabb, 6=taua, 7=taub
  !=============================================================================
  !-----------------------------------------------------------------------------
  ! j7_f_zeta: 2nd-order j7 AD spin interpolation function f(z) (ideriv=2).
  !-----------------------------------------------------------------------------
  pure type(j7) function j7_f_zeta(z) result(fz)
    type(j7), intent(in) :: z
    fz = (j7_pow(1.0_wp + z, 4.0_wp/3.0_wp) + j7_pow(1.0_wp - z, 4.0_wp/3.0_wp) - 2.0_wp) / (CBRT2_4 - 2.0_wp)
  end function j7_f_zeta

  !-----------------------------------------------------------------------------
  ! j7_f_zeta_k: 2nd-order j7 AD kinetic spin-scaling factor ds(z) (ideriv=2).
  !-----------------------------------------------------------------------------
  pure type(j7) function j7_f_zeta_k(z) result(fzk)
    type(j7), intent(in) :: z
    fzk = 0.5_wp * (j7_pow(1.0_wp + z, 5.0_wp/3.0_wp) + j7_pow(1.0_wp - z, 5.0_wp/3.0_wp))
  end function j7_f_zeta_k

  !-----------------------------------------------------------------------------
  ! j7_mphi: 2nd-order j7 AD spin-scaling factor phi(z) (ideriv=2).
  !-----------------------------------------------------------------------------
  pure type(j7) function j7_mphi(z) result(phi)
    type(j7), intent(in) :: z
    phi = 0.5_wp * (j7_pow(1.0_wp + z, 2.0_wp/3.0_wp) + j7_pow(1.0_wp - z, 2.0_wp/3.0_wp))
  end function j7_mphi

  !-----------------------------------------------------------------------------
  ! j7_pw92_g: 2nd-order j7 AD PW92 auxiliary function G(rs) (ideriv=2).
  !-----------------------------------------------------------------------------
  pure type(j7) function j7_pw92_g(imod, k, rs) result(g)
    integer, intent(in)  :: imod, k
    type(j7), intent(in) :: rs
    real(wp) :: a
    type(j7) :: sq, q
    if (imod == 0) then
      a = PW92_A0(k)
    else
      a = PW92_A1(k)
    end if
    sq = j7_sqrt(rs)
    q  = sq*(PW92_B1(k) + sq*(PW92_B2(k) + sq*(PW92_B3(k) + sq*PW92_B4(k))))
    g  = (-2.0_wp * a) * (1.0_wp + PW92_AL(k) * rs) * j7_log1p(1.0_wp / ((2.0_wp * a) * q))
  end function j7_pw92_g

  !-----------------------------------------------------------------------------
  ! j7_pw92_dg_drs: 2nd-order j7 AD PW92 derivative dG/drs (for r2SCAN ideriv=2).
  !-----------------------------------------------------------------------------
  pure type(j7) function j7_pw92_dg_drs(imod, k, rs) result(dg)
    integer, intent(in)  :: imod, k
    type(j7), intent(in) :: rs
    real(wp) :: a
    type(j7) :: sq, q, dq
    if (imod == 0) then
      a = PW92_A0(k)
    else
      a = PW92_A1(k)
    end if
    sq = j7_sqrt(rs)
    q  = sq*(PW92_B1(k) + sq*(PW92_B2(k) + sq*(PW92_B3(k) + sq*PW92_B4(k))))
    dq = (0.5_wp*PW92_B1(k))/sq + PW92_B2(k) + (1.5_wp*PW92_B3(k))*sq + (2.0_wp*PW92_B4(k))*rs
    dg = (-2.0_wp*a*PW92_AL(k)) * j7_log1p(1.0_wp / ((2.0_wp*a)*q)) &
       + (2.0_wp*a) * (1.0_wp + PW92_AL(k)*rs) * dq / (q * (1.0_wp + (2.0_wp*a)*q))
  end function j7_pw92_dg_drs

  !-----------------------------------------------------------------------------
  ! j7_pw92_eps: 2nd-order j7 AD full spin-polarized PW92 LDA correlation (ideriv=2).
  !-----------------------------------------------------------------------------
  pure type(j7) function j7_pw92_eps(imod, rs, z) result(ec)
    integer, intent(in)  :: imod
    type(j7), intent(in) :: rs, z
    real(wp) :: fz20
    type(j7) :: g1, g2, g3, fz
    if (imod == 0) then
      fz20 = PW92_FZ20_0
    else
      fz20 = PW92_FZ20_1
    end if
    g1 = j7_pw92_g(imod, 1, rs)
    g2 = j7_pw92_g(imod, 2, rs)
    g3 = j7_pw92_g(imod, 3, rs)
    fz = j7_f_zeta(z)
    ec = g1 + (z**4)*fz*(g2 - g1 + g3/fz20) - fz*(g3/fz20)
  end function j7_pw92_eps

  ! Cancellation-free antiparallel Stoll PW92 energy per unit volume in j7
  !-----------------------------------------------------------------------------
  ! j7_pw92_stoll_perp_vol: 2nd-order j7 AD cancellation-free antiparallel Stoll
  !   PW92 correlation energy density rho*ec_perp(rhoa, rhob) (ideriv=2).
  !-----------------------------------------------------------------------------
  pure type(j7) function j7_pw92_stoll_perp_vol(imod, ra, rb) result(fc_ab)
    integer, intent(in)  :: imod
    type(j7), intent(in) :: ra, rb
    type(j7) :: rho, rs, z, rmin, d, t, rsa, rsb, fz, fzdif1, omz4
    type(j7) :: g1, g2, g3, g2a, g2b, sq, sqa, q0, qa, qdif, gdif2, p12, p1, p32, p2, arg
    real(wp) :: fz20, a2
    rho = ra + rb
    rs  = RS_FACTOR * j7_pow(rho, -1.0_wp/3.0_wp)
    if (ra%v <= rb%v) then
      rmin = ra
    else
      rmin = rb
    end if
    d = (2.0_wp * rmin) / rho
    z = (ra - rb) / rho
    if (d%v >= 0.1_wp) then
      rsa   = RS_FACTOR * j7_pow(ra, -1.0_wp/3.0_wp)
      rsb   = RS_FACTOR * j7_pow(rb, -1.0_wp/3.0_wp)
      fc_ab = rho * j7_pw92_eps(imod, rs, z) - ra * j7_pw92_g(imod, 2, rsa) - rb * j7_pw92_g(imod, 2, rsb)
    else
      if (imod == 0) then
        fz20 = PW92_FZ20_0; a2 = PW92_A0(2)
      else
        fz20 = PW92_FZ20_1; a2 = PW92_A1(2)
      end if
      t      = j7_log1p(-0.5_wp * d)
      rsa    = rs * j7_exp((-1.0_wp/3.0_wp) * t)
      rsb    = RS_FACTOR * j7_pow(rmin, -1.0_wp/3.0_wp)
      g1     = j7_pw92_g(imod, 1, rs)
      g2     = j7_pw92_g(imod, 2, rs)
      g3     = j7_pw92_g(imod, 3, rs)
      g2a    = j7_pw92_g(imod, 2, rsa)
      g2b    = j7_pw92_g(imod, 2, rsb)
      fzdif1 = (CBRT2_4 * j7_expm1((4.0_wp/3.0_wp)*t) + j7_pow(d, 4.0_wp/3.0_wp)) / (CBRT2_4 - 2.0_wp)
      fz     = 1.0_wp + fzdif1
      omz4   = d * (2.0_wp - d) * (1.0_wp + z * z)
      sq     = j7_sqrt(rs)
      sqa    = j7_sqrt(rsa)
      p12    = -sq        * j7_expm1((-1.0_wp/6.0_wp) * t)
      p1     = -rs        * j7_expm1((-1.0_wp/3.0_wp) * t)
      p32    = -(rs * sq) * j7_expm1(-0.5_wp * t)
      p2     = -(rs * rs) * j7_expm1((-2.0_wp/3.0_wp) * t)
      qdif   = PW92_B1(2)*p12 + PW92_B2(2)*p1 + PW92_B3(2)*p32 + PW92_B4(2)*p2
      q0     = sq  * (PW92_B1(2) + sq  * (PW92_B2(2) + sq  * (PW92_B3(2) + sq  * PW92_B4(2))))
      qa     = sqa * (PW92_B1(2) + sqa * (PW92_B2(2) + sqa * (PW92_B3(2) + sqa * PW92_B4(2))))
      arg    = (-qdif) / ((1.0_wp + (2.0_wp*a2)*qa) * q0)
      if (arg%v < 0.0_wp) arg = j7_const(0.0_wp)
      gdif2  = (-2.0_wp*a2) * (PW92_AL(2)*p1*j7_log1p(1.0_wp/((2.0_wp*a2)*q0)) &
               + (1.0_wp + PW92_AL(2)*rsa)*j7_log1p(arg))
      fc_ab  = rho * ((fzdif1 - omz4*fz)*(g2 - g1 + g3/fz20) - fzdif1*(g3/fz20) + gdif2 + 0.5_wp*d*(g2a - g2b))
    end if
  end function j7_pw92_stoll_perp_vol

  !-----------------------------------------------------------------------------
  ! j7_vwn5_aux: 2nd-order j7 AD VWN5 auxiliary function (ideriv=2).
  !-----------------------------------------------------------------------------
  pure type(j7) function j7_vwn5_aux(k, rs) result(val)
    integer, intent(in)  :: k
    type(j7), intent(in) :: rs
    real(wp) :: b, c, x0, q, f1, f2, f3
    type(j7) :: x, fx, lrs, lx0, xm
    b  = VWN_B(k); c = VWN_C(k); x0 = VWN_X0(k)
    x  = j7_sqrt(rs)
    fx = rs + b*x + c
    q  = sqrt(4.0_wp*c - b*b)
    f1 = 2.0_wp*b / q
    f2 = b*x0 / (x0*x0 + b*x0 + c)
    f3 = 2.0_wp*(2.0_wp*x0 + b) / q
    if (2.0_wp*rs%v >= fx%v) then
      lrs = j7_log1p((-b*x - c) / fx)
    else
      lrs = j7_log(rs / fx)
    end if
    xm = (x - x0)**2
    if (2.0_wp*xm%v >= fx%v) then
      lx0 = j7_log1p((xm - fx) / fx)
    else
      lx0 = j7_log(xm / fx)
    end if
    val = VWN_A(k) * (lrs + (f1 - f2*f3)*j7_atan(q / (2.0_wp*x + b)) - f2*lx0)
  end function j7_vwn5_aux

  !-----------------------------------------------------------------------------
  ! j7_pz81_eps: 2nd-order j7 AD PZ81 spin-polarized LDA correlation (ideriv=2).
  !-----------------------------------------------------------------------------
  pure type(j7) function j7_pz81_eps(rs, z) result(ec)
    type(j7), intent(in) :: rs, z
    type(j7) :: e1, e2, sq, lrs
    if (rs%v >= 1.0_wp) then
      sq = j7_sqrt(rs)
      e1 = PZ_GAM(1) / (1.0_wp + PZ_B1(1)*sq + PZ_B2(1)*rs)
      e2 = PZ_GAM(2) / (1.0_wp + PZ_B1(2)*sq + PZ_B2(2)*rs)
    else
      lrs = j7_log(rs)
      e1  = PZ_A(1)*lrs + PZ_B(1) + PZ_C(1)*rs*lrs + PZ_D(1)*rs
      e2  = PZ_A(2)*lrs + PZ_B(2) + PZ_C(2)*rs*lrs + PZ_D(2)*rs
    end if
    ec = e1 + (e2 - e1) * j7_f_zeta(z)
  end function j7_pz81_eps

  !-----------------------------------------------------------------------------
  ! j7_pbe_c_core: 2nd-order j7 AD PBE / revTPSS correlation per electron for
  !   arbitrary spin polarization (ideriv=2).
  !-----------------------------------------------------------------------------
  pure subroutine j7_pbe_c_core(irev, rs, z, xt2, ec_tot, ec_h)
    integer, intent(in)   :: irev
    type(j7), intent(in)  :: rs, z, xt2
    type(j7), intent(out) :: ec_tot, ec_h
    type(j7) :: phi, phi3, t2, beta_v, ec_lda, u, A_v, y, g_term
    phi    = j7_mphi(z)
    phi3   = phi**3
    t2     = xt2 / ((16.0_wp * CBRT2_2) * (phi * phi) * rs)
    if (irev == 0) then
      beta_v = j7_const(BETA_PBE)
    else
      beta_v = BETA_PBE * (1.0_wp + 0.1_wp * rs) / (1.0_wp + 0.1778_wp * rs)
    end if
    ec_lda = j7_pw92_eps(1, rs, z)
    u      = (-ec_lda) / (GAMMA_PBE * phi3)
    if (u%v > 500.0_wp) then
      ec_h   = (GAMMA_PBE * phi3) * j7_log1p((beta_v / GAMMA_PBE) * t2)
      ec_tot = ec_lda + ec_h
    else
      A_v = (beta_v / GAMMA_PBE) / j7_expm1(u)
      y   = A_v * t2
      if (y%v > 1.0e100_wp) then
        ec_tot = j7_const(0.0_wp)
        ec_h   = -ec_lda
      else
        ec_tot = (GAMMA_PBE * phi3) * j7_log1p(j7_expm1(-u) / (1.0_wp + y + y*y))
        if (y%v < 1.0e6_wp) then
          g_term = (beta_v / GAMMA_PBE) * t2 * (1.0_wp + y) / (1.0_wp + y + y*y)
          ec_h   = (GAMMA_PBE * phi3) * j7_log1p(g_term)
        else
          ec_h = ec_tot - ec_lda
        end if
      end if
    end if
  end subroutine j7_pbe_c_core

  !-----------------------------------------------------------------------------
  ! j7_eval_c_uks: Compact 2nd-order j7 AD UKS correlation evaluator for all 16
  !   correlation functionals (used strictly when ideriv = 2).
  !-----------------------------------------------------------------------------
  pure type(j7) function j7_eval_c_uks(c_id, rhoa_in, rhob_in, sigaa_in, sigab_in, sigbb_in, taua_in, taub_in) result(fc)
    integer, intent(in)  :: c_id
    real(wp), intent(in) :: rhoa_in, rhob_in, sigaa_in, sigab_in, sigbb_in, taua_in, taub_in
    type(j7) :: ra, rb, sa, sab, sb, taua, taub, rho, z, r13, rs, sigtot, r83, xt2, s2, phi, phi3, t2
    type(j7) :: e1, e2, e3, fz, fzk, omz4, ec_lda, ec_h, ec_tot
    type(j7) :: c_p86, x1sq, mphi_p86, dz_p86
    type(j7) :: om, del, tmp1, tmp2, tmp3
    type(j7) :: u, A_v, y, cxc, h1
    type(j7) :: c00, xi2, c0, aux, ea, eb, par_def, f0, tautot
    type(j7) :: gc, elda0, elsda0, elsda1, delda0, delsda0, delsda1, dg1, dg2, dg3
    type(j7) :: epbe, b_rs, y_r2, dy, om_g, h1_r2, ec1, om_ginf, h0_r2, ec0, alpha, fa
    type(j7) :: xa2, xb2, ta, tb, hm, vos, fc_perp, tm08
    type(j3) :: fc3, r3_s, s3_s, rs3, xt3, ea3, eb3, etmp3
    real(wp) :: tol, nu, beta_pw, c1, c2, h_a1, cf, c0_vec(4), ff(0:7), dfc2, ca(12), cb(12)
    logical  :: has_a, has_b
    integer  :: irev, k

    if (DFTxc_is_mgga(c_id)) then
      tol = MGGA_TOL
    else
      tol = DENS_TOL
    end if
    has_a = (rhoa_in > tol)
    has_b = (rhob_in > tol)
    if (.not. has_a .and. .not. has_b) then
      fc = j7_const(0.0_wp); return
    end if

    ! Single-spin polarized limit: reuse fast 3-var jet and embed cleanly into j7
    if (.not. has_b) then
      fc3 = j3_eval_c_constz(c_id, 1, rhoa_in, sigaa_in, taua_in)
      fc  = j3_to_j7_spin(fc3, 1)
      return
    else if (.not. has_a) then
      fc3 = j3_eval_c_constz(c_id, 1, rhob_in, sigbb_in, taub_in)
      fc  = j3_to_j7_spin(fc3, 2)
      return
    end if

    ra     = j7_var(rhoa_in, 1)
    rb     = j7_var(rhob_in, 2)
    sa     = j7_var(max(sigaa_in, 0.0_wp), 3)
    sab    = j7_var(sigab_in, 4)
    sb     = j7_var(max(sigbb_in, 0.0_wp), 5)
    taua   = j7_var(max(taua_in, 0.0_wp), 6)
    taub   = j7_var(max(taub_in, 0.0_wp), 7)
    rho    = ra + rb
    z      = (ra - rb) / rho
    r13    = j7_pow(rho, 1.0_wp/3.0_wp)
    rs     = RS_FACTOR / r13
    sigtot = sa + 2.0_wp*sab + sb
    if (sigtot%v < 0.0_wp) sigtot%v = 0.0_wp
    r83    = (rho * rho) * (r13 * r13)
    xt2    = sigtot / r83

    select case (c_id)
    case (XC_C_VWN5)
      e1   = j7_vwn5_aux(1, rs)
      e2   = j7_vwn5_aux(2, rs)
      e3   = j7_vwn5_aux(3, rs)
      fz   = j7_f_zeta(z)
      omz4 = (1.0_wp - z)*(1.0_wp + z)*(1.0_wp + z*z)
      fc   = rho * (e1 + (e3*fz*omz4)/PW92_FZ20_1 + (e2 - e1)*fz*(z**4))

    case (XC_C_P86)
      ec_lda = j7_pz81_eps(rs, z)
      if (sigtot%v <= 1.0e-40_wp) then
        fc = rho * ec_lda
      else
        c_p86    = 0.001667_wp + (0.002568_wp + 0.023266_wp*rs + 7.389e-6_wp*(rs*rs)) / &
                   (1.0_wp + 8.723_wp*rs + 0.472_wp*(rs*rs) + 0.07389_wp*(rs**3))
        x1sq     = (RS_FACTOR * xt2) / rs
        mphi_p86 = (0.19195_wp * 0.004235_wp) * j7_sqrt(x1sq) / c_p86
        dz_p86   = j7_sqrt(j7_f_zeta_k(z))
        fc       = rho * (ec_lda + (x1sq * j7_exp(-mphi_p86) * c_p86) / dz_p86)
      end if

    case (XC_C_LYP)
      om   = j7_exp(-0.2533_wp / r13) / (1.0_wp + 0.349_wp / r13) / ((rho**3) * r13 * r13)
      del  = 0.2533_wp / r13 + (0.349_wp / r13) / (1.0_wp + 0.349_wp / r13)
      cf   = 0.3_wp * (3.0_wp * PI * PI)**(2.0_wp/3.0_wp)
      tmp1 = (-0.04918_wp * 4.0_wp) * ra * rb / (rho * (1.0_wp + 0.349_wp / r13))
      tmp2 = ra * rb * ( ((2.0_wp**(11.0_wp/3.0_wp))*cf) * (j7_pow(ra, 8.0_wp/3.0_wp) + j7_pow(rb, 8.0_wp/3.0_wp)) &
           + (47.0_wp/18.0_wp - (7.0_wp/18.0_wp)*del)*sigtot &
           - (2.5_wp - del/18.0_wp)*(sa + sb) &
           - ((del - 11.0_wp)/9.0_wp)*((ra/rho)*sa + (rb/rho)*sb) )
      tmp3 = (-2.0_wp/3.0_wp)*(rho*rho)*sigtot + ((2.0_wp/3.0_wp)*(rho*rho) - ra*ra)*sb &
           + ((2.0_wp/3.0_wp)*(rho*rho) - rb*rb)*sa
      fc   = tmp1 - (0.04918_wp * 0.132_wp) * om * (tmp2 + tmp3)

    case (XC_C_PW91)
      nu      = (16.0_wp / PI) * (3.0_wp * PI * PI)**(1.0_wp/3.0_wp)
      beta_pw = nu * 0.004235_wp
      c1      = beta_pw * beta_pw / 0.18_wp
      c2      = 0.18_wp / beta_pw
      phi     = j7_mphi(z)
      phi3    = phi**3
      t2      = xt2 / ((16.0_wp * CBRT2_2) * (phi * phi) * rs)
      ec_lda  = j7_pw92_eps(0, rs, z)
      u       = (-ec_lda) / (c1 * phi3)
      if (u%v > 500.0_wp) then
        ec_tot = ec_lda + (c1 * phi3) * j7_log1p(c2 * t2)
      else
        A_v = c2 / j7_expm1(u)
        y   = A_v * t2
        if (y%v > 1.0e100_wp) then
          ec_tot = j7_const(0.0_wp)
        else
          ec_tot = (c1 * phi3) * j7_log1p(j7_expm1(-u) / (1.0_wp + y + y*y))
        end if
      end if
      cxc  = (2.568_wp + 23.266_wp*rs + 0.007389_wp*(rs*rs)) / &
             (1000.0_wp*(1.0_wp + 8.723_wp*rs + 0.472_wp*(rs*rs) + 0.07389_wp*(rs**3)))
      h_a1 = -100.0_wp * (4.0_wp/PI) * (4.0_wp/(9.0_wp*PI))**(1.0_wp/3.0_wp)
      h1   = nu * (cxc - 2.568e-3_wp + 3.0_wp*0.001667_wp/7.0_wp) * phi3 * t2 * j7_exp(h_a1*rs*phi3*phi*t2)
      fc   = rho * (ec_tot + h1)

    case (XC_C_PBE)
      call j7_pbe_c_core(0, rs, z, xt2, ec_tot, ec_h)
      fc = rho * ec_tot

    case (XC_C_TPSS, XC_C_REVTPSS)
      if (c_id == XC_C_TPSS) then
        irev = 0; c0_vec = TPSS_C_C0
      else
        irev = 1; c0_vec = REVTPSS_C_C0
      end if
      call j7_pbe_c_core(irev, rs, z, xt2, ec_tot, ec_h)
      tautot = taua + taub
      if (tautot%v < TAU_FLOOR) tautot = j7_const(TAU_FLOOR)
      aux = sigtot / (8.0_wp * rho * tautot)
      if (aux%v >= 1.0_wp) aux = j7_const(1.0_wp)
      c00 = c0_vec(1) + (z*z)*(c0_vec(2) + (z*z)*(c0_vec(3) + (z*z)*c0_vec(4)))
      xi2 = (4.0_wp*(rb*rb*sa - 2.0_wp*ra*rb*sab + ra*ra*sb)) / &
            ((4.0_wp*(3.0_wp*PI*PI)**(2.0_wp/3.0_wp)) * (rho**4) * (r13*r13))
      if (xi2%v < 0.0_wp) xi2%v = 0.0_wp
      c0  = c00 / ((1.0_wp + 0.5_wp*xi2*(j7_pow((2.0_wp*ra)/rho, -4.0_wp/3.0_wp) &
            + j7_pow((2.0_wp*rb)/rho, -4.0_wp/3.0_wp)))**4)
      ! Spin-channel fully polarized GGA correlation via fast j3 + embed
      r3_s = j3_var(rhoa_in, 1); s3_s = j3_var(max(sigaa_in, 0.0_wp), 2)
      rs3  = RS_FACTOR * j3_pow(r3_s, -1.0_wp/3.0_wp)
      xt3  = s3_s / j3_pow(r3_s, 8.0_wp/3.0_wp)
      call j3_pbe_c_constz(irev, 1, rs3, xt3, ea3, etmp3)
      ea = j3_to_j7_spin(ea3, 1)

      r3_s = j3_var(rhob_in, 1); s3_s = j3_var(max(sigbb_in, 0.0_wp), 2)
      rs3  = RS_FACTOR * j3_pow(r3_s, -1.0_wp/3.0_wp)
      xt3  = s3_s / j3_pow(r3_s, 8.0_wp/3.0_wp)
      call j3_pbe_c_constz(irev, 1, rs3, xt3, eb3, etmp3)
      eb = j3_to_j7_spin(eb3, 2)

      par_def = j7_const(0.0_wp)
      if (ec_tot%v < ea%v) par_def = par_def + (ra/rho) * (ec_tot - ea)
      if (ec_tot%v < eb%v) par_def = par_def + (rb/rho) * (ec_tot - eb)
      f0 = ec_tot*(1.0_wp - aux*aux) + (1.0_wp + c0)*(aux*aux)*par_def
      fc = rho * f0 * (1.0_wp + TPSS_C_D * f0 * (aux**3))

    case (XC_C_R2SCAN)
      call r2scan_poly_coeffs(R2SCAN_C1C, R2SCAN_C2C, R2SCAN_DC, ff)
      dfc2 = 0.0_wp
      do k = 1, 7
        dfc2 = dfc2 + real(k, wp) * ff(k)
      end do
      s2      = XT2S2 * xt2
      phi     = j7_mphi(z)
      phi3    = phi**3
      t2      = xt2 / ((16.0_wp * CBRT2_2) * (phi * phi) * rs)
      fz      = j7_f_zeta(z)
      fzk     = j7_f_zeta_k(z)
      gc      = (1.0_wp - (SCAN_G_CNST * (CBRT2 - 1.0_wp)) * fz) * (1.0_wp - z**12)
      elda0   = (-SCAN_B1C) / (1.0_wp + SCAN_B2C*j7_sqrt(rs) + SCAN_B3C*rs)
      elsda0  = elda0 * gc
      elsda1  = j7_pw92_eps(1, rs, z)
      delda0  = SCAN_B1C * ((0.5_wp*SCAN_B2C)/j7_sqrt(rs) + SCAN_B3C) / &
                ((1.0_wp + SCAN_B2C*j7_sqrt(rs) + SCAN_B3C*rs)**2)
      delsda0 = delda0 * gc
      dg1     = j7_pw92_dg_drs(1, 1, rs)
      dg2     = j7_pw92_dg_drs(1, 2, rs)
      dg3     = j7_pw92_dg_drs(1, 3, rs)
      delsda1 = dg1 + (z**4)*fz*(dg2 - dg1 + dg3/PW92_FZ20_1) - fz*(dg3/PW92_FZ20_1)
      epbe    = j7_expm1((-elsda1) / (GAMMA_PBE * phi3))
      b_rs    = BETA_PBE * (1.0_wp + 0.1_wp * rs) / (1.0_wp + 0.1778_wp * rs)
      y_r2    = (b_rs * t2) / (GAMMA_PBE * epbe)
      dy      = (dfc2 / (27.0_wp * GAMMA_PBE)) * &
                (20.0_wp*rs*(delsda0 - delsda1) - 45.0_wp*R2SCAN_ETA*(elsda0 - elsda1)) * &
                s2 * j7_exp(-(s2*s2) / (R2SCAN_DP2**4)) / (fzk * phi3 * epbe)
      om_g    = -j7_expm1(-0.25_wp * j7_log1p(4.0_wp * (y_r2 - dy)))
      h1_r2   = (GAMMA_PBE * phi3) * j7_log1p(epbe * om_g)
      ec1     = elsda1 + h1_r2
      om_ginf = -j7_expm1(-0.25_wp * j7_log1p((4.0_wp * SCAN_CHI_INF) * s2))
      h0_r2   = SCAN_B1C * j7_log1p(j7_expm1((-1.0_wp / SCAN_B1C) * elda0) * om_ginf)
      ec0     = (elda0 + h0_r2) * gc
      tautot  = taua + taub
      alpha   = (tautot - sigtot/(8.0_wp*rho)) / &
                ((K_FACTOR_C / CBRT2_2) * fzk * (rho * r13 * r13) + (R2SCAN_ETA / 8.0_wp) * (sigtot / rho))
      fa      = j7_r2scan_f_alpha(alpha, R2SCAN_C1C, R2SCAN_C2C, R2SCAN_DC, ff)
      fc      = rho * (ec1 + fa * (ec0 - ec1))

    case (XC_C_B97, XC_C_HCTH407, XC_C_WB97XD)
      ! Parallel channels via fast j3, antiparallel via cancellation-free j7 Stoll
      fc = j3_to_j7_spin(j3_eval_c_constz(c_id, 1, rhoa_in, sigaa_in, taua_in), 1) &
         + j3_to_j7_spin(j3_eval_c_constz(c_id, 1, rhob_in, sigbb_in, taub_in), 2)
      xa2     = sa / j7_pow(ra, 8.0_wp/3.0_wp)
      xb2     = sb / j7_pow(rb, 8.0_wp/3.0_wp)
      fc_perp = j7_pw92_stoll_perp_vol(0, ra, rb)
      if (c_id == XC_C_B97)     fc = fc + fc_perp * j7_b97_g(0.006_wp, B97_CAB,     0.5_wp*(xa2 + xb2))
      if (c_id == XC_C_HCTH407) fc = fc + fc_perp * j7_b97_g(0.006_wp, HCTH407_CAB, 0.5_wp*(xa2 + xb2))
      if (c_id == XC_C_WB97XD)  fc = fc + fc_perp * j7_b97_g(0.006_wp, WB97XD_CAB,  0.5_wp*(xa2 + xb2))

    case (XC_C_B97MRV, XC_C_WB97MV)
      fc = j3_to_j7_spin(j3_eval_c_constz(c_id, 1, rhoa_in, sigaa_in, taua_in), 1) &
         + j3_to_j7_spin(j3_eval_c_constz(c_id, 1, rhob_in, sigbb_in, taub_in), 2)
      xa2     = sa / j7_pow(ra, 8.0_wp/3.0_wp)
      xb2     = sb / j7_pow(rb, 8.0_wp/3.0_wp)
      ta      = taua / j7_pow(ra, 5.0_wp/3.0_wp)
      tb      = taub / j7_pow(rb, 5.0_wp/3.0_wp)
      if (tb%v <= ta%v) then
        if (ta%v <= TAU_FLOOR) then
          hm = j7_const(0.0_wp)
        else
          hm = tb / (1.0_wp + tb / ta)
        end if
      else
        if (tb%v <= TAU_FLOOR) then
          hm = j7_const(0.0_wp)
        else
          hm = ta / (1.0_wp + ta / tb)
        end if
      end if
      vos     = 2.0_wp / (1.0_wp + (2.0_wp / K_FACTOR_C) * hm)
      fc_perp = j7_pw92_stoll_perp_vol(1, ra, rb)
      if (c_id == XC_C_B97MRV) then
        fc = fc + fc_perp * j7_b97mv_g(0.006_wp, 5, B97MV_COS, B97MV_NOS, B97MV_MOS, 0.5_wp*(xa2 + xb2), vos)
      else
        fc = fc + fc_perp * j7_b97mv_g(0.006_wp, 6, WB97MV_COS, WB97MV_NOS, WB97MV_MOS, 0.5_wp*(xa2 + xb2), vos)
      end if

    case (XC_C_M062X)
      fc = j3_to_j7_spin(j3_eval_c_constz(c_id, 1, rhoa_in, sigaa_in, taua_in), 1) &
         + j3_to_j7_spin(j3_eval_c_constz(c_id, 1, rhob_in, sigbb_in, taub_in), 2)
      if (taua_in < TAU_FLOOR) taua = j7_var(TAU_FLOOR, 6)
      if (taub_in < TAU_FLOOR) taub = j7_var(TAU_FLOOR, 7)
      xa2     = sa / j7_pow(ra, 8.0_wp/3.0_wp)
      xb2     = sb / j7_pow(rb, 8.0_wp/3.0_wp)
      ta      = taua / j7_pow(ra, 5.0_wp/3.0_wp)
      tb      = taub / j7_pow(rb, 5.0_wp/3.0_wp)
      fc_perp = j7_pw92_stoll_perp_vol(1, ra, rb)
      fc = fc + fc_perp * ( &
           j7_b97_g(M062X_GAMMA_AB, M062X_CAB, xa2 + xb2) &
         + j7_gvt4(M062X_ALPHA_AB, M062X_DAB, xa2 + xb2, 2.0_wp*(ta + tb - 2.0_wp*K_FACTOR_C)) )

    case (XC_C_MN15L, XC_C_MN15)
      if (c_id == XC_C_MN15L) then
        ca = MN15L_CA; cb = MN15L_CB
      else
        ca = MN15_CA;  cb = MN15_CB
      end if
      tautot = taua + taub
      tm08   = CBRT2_2 * tautot / (rho * r13 * r13)
      ec_lda = j7_pw92_eps(1, rs, z)
      call j7_pbe_c_core(0, rs, z, xt2, ec_tot, ec_h)
      fc = rho * (j7_poly_w(12, ca, tm08) * ec_lda + j7_poly_w(12, cb, tm08) * ec_h)

    case default
      fc = j7_const(0.0_wp)
    end select
  end function j7_eval_c_uks


  !=============================================================================
  ! Section 11: Public Evaluation API (Batched & Single-Point, RKS & UKS)
  !
  ! Architecture:
  !   * ideriv = 0 and ideriv = 1 use L1-cache-blocked (XC_BLK = 128) flat
  !     vectorized analytical kernels (Sections 7 & 8) with hoisted functional
  !     dispatch -- zero AD overhead and Libxc/DFTxclib.F-class throughput.
  !   * ideriv = 2 uses the compact 2nd-order forward-mode AD engine (j3/j7,
  !     Sections 3, 4, 6, 9, 10) for exact 1st & 2nd derivatives without code
  !     bloat.
  !=============================================================================

  !-----------------------------------------------------------------------------
  ! decompose_xc_id: Splits any public functional ID (XC_X_*, XC_C_*, XC_XC_*)
  !   into its constituent exchange ID (x_id; 0 if correlation-only) and
  !   correlation ID (c_id; 0 if exchange-only).
  !-----------------------------------------------------------------------------
  pure subroutine decompose_xc_id(func_id, x_id, c_id)
    integer, intent(in)  :: func_id
    integer, intent(out) :: x_id, c_id
    x_id = 0; c_id = 0
    if (func_id >= 1 .and. func_id <= 99) then
      x_id = func_id
    else if (func_id >= 101 .and. func_id <= 199) then
      c_id = func_id
    else
      select case (func_id)
      case (XC_XC_SVWN5);   x_id = XC_X_LDA;     c_id = XC_C_VWN5
      case (XC_XC_BP86);    x_id = XC_X_B88;     c_id = XC_C_P86
      case (XC_XC_BLYP);    x_id = XC_X_B88;     c_id = XC_C_LYP
      case (XC_XC_BPW91);   x_id = XC_X_B88;     c_id = XC_C_PW91
      case (XC_XC_PBE);     x_id = XC_X_PBE;     c_id = XC_C_PBE
      case (XC_XC_PW91);    x_id = XC_X_PW91;    c_id = XC_C_PW91
      case (XC_XC_B97);     x_id = XC_X_B97;     c_id = XC_C_B97
      case (XC_XC_HCTH407); x_id = XC_X_HCTH407; c_id = XC_C_HCTH407
      case (XC_XC_TPSS);    x_id = XC_X_TPSS;    c_id = XC_C_TPSS
      case (XC_XC_REVTPSS); x_id = XC_X_REVTPSS; c_id = XC_C_REVTPSS
      case (XC_XC_R2SCAN);  x_id = XC_X_R2SCAN;  c_id = XC_C_R2SCAN
      case (XC_XC_MN15L);   x_id = XC_X_MN15L;   c_id = XC_C_MN15L
      case (XC_XC_B97MRV);  x_id = XC_X_B97MRV;  c_id = XC_C_B97MRV
      case (XC_XC_WB97XD);  x_id = XC_X_WB97XD;  c_id = XC_C_WB97XD
      case (XC_XC_WB97MV);  x_id = XC_X_WB97MV;  c_id = XC_C_WB97MV
      case (XC_XC_M062X);   x_id = XC_X_M062X;   c_id = XC_C_M062X
      case (XC_XC_MN15);    x_id = XC_X_MN15;    c_id = XC_C_MN15
      end select
    end if
  end subroutine decompose_xc_id

  !-----------------------------------------------------------------------------
  ! scale_x_spin_to_rks: Converts a 2nd-order single-spin exchange jet
  !   f_x^spin(rho/2, sig/4, tau/2) into the total closed-shell RKS jet
  !   f_x^RKS(rho, sig, tau) = 2 * f_x^spin(rho/2, sig/4, tau/2) (used for
  !   ideriv = 2).
  !-----------------------------------------------------------------------------
  pure type(j3) function scale_x_spin_to_rks(xs) result(xr)
    type(j3), intent(in) :: xs
    xr%v    = 2.0_wp   * xs%v
    xr%g(1) =            xs%g(1)
    xr%g(2) = 0.5_wp   * xs%g(2)
    xr%g(3) =            xs%g(3)
    xr%h(1) = 0.5_wp   * xs%h(1)
    xr%h(2) = 0.25_wp  * xs%h(2)
    xr%h(3) = 0.5_wp   * xs%h(3)
    xr%h(4) = 0.125_wp * xs%h(4)
    xr%h(5) = 0.25_wp  * xs%h(5)
    xr%h(6) = 0.5_wp   * xs%h(6)
  end function scale_x_spin_to_rks

  !-----------------------------------------------------------------------------
  ! DFTxc_eval_rks: Batched closed-shell (RKS) XC functional evaluation over
  !   npt grid points.
  !   Inputs : func_id (XC_X_*/XC_C_*/XC_XC_*), ideriv (0, 1, or 2), npt,
  !            rho(npt) = total density, optional sigma(npt) = |grad(rho)|^2,
  !            optional tau(npt) = (1/2) sum_i n_i |grad(psi_i)|^2.
  !   Outputs: optional zk(npt) = f_xc energy density per unit volume,
  !            optional 1st partial derivatives (vrho, vsigma, vtau),
  !            optional 2nd partial derivatives (v2rho2..v2tau2).
  !-----------------------------------------------------------------------------
  pure subroutine DFTxc_eval_rks(func_id, ideriv, npt, rho, sigma, tau, &
      zk, vrho, vsigma, vtau, &
      v2rho2, v2rhosigma, v2rhotau, v2sigma2, v2sigmatau, v2tau2)
    integer,  intent(in) :: func_id, ideriv, npt
    real(wp), intent(in) :: rho(npt)
    real(wp), intent(in),  optional :: sigma(npt), tau(npt)
    real(wp), intent(out), optional :: zk(npt)
    real(wp), intent(out), optional :: vrho(npt), vsigma(npt), vtau(npt)
    real(wp), intent(out), optional :: v2rho2(npt), v2rhosigma(npt), v2rhotau(npt)
    real(wp), intent(out), optional :: v2sigma2(npt), v2sigmatau(npt), v2tau2(npt)

    integer, parameter :: XC_BLK = 128
    integer  :: x_id, c_id, i, i1, i2, nb, k
    real(wp) :: r_i, s_i, t_i
    real(wp) :: r_b(XC_BLK), s_b(XC_BLK), t_b(XC_BLK)
    real(wp) :: rx_b(XC_BLK), sx_b(XC_BLK), tx_b(XC_BLK)
    real(wp) :: zk_b(XC_BLK), vr_b(XC_BLK), vs_b(XC_BLK), vt_b(XC_BLK)
    type(j3) :: res
    logical  :: has_s, has_t, want_zk, want_vr, want_vs, want_vt

    if (npt <= 0) return
    call decompose_xc_id(func_id, x_id, c_id)
    has_s   = present(sigma)
    has_t   = present(tau)
    want_zk = present(zk)
    want_vr = present(vrho)
    want_vs = present(vsigma)
    want_vt = present(vtau)

    if (ideriv <= 1) then
      ! Fast L1-cache-blocked vectorized flat analytical path (ideriv = 0 or 1)
      do i1 = 1, npt, XC_BLK
        i2 = min(i1 + XC_BLK - 1, npt)
        nb = i2 - i1 + 1
        do k = 1, nb
          r_b(k)  = max(rho(i1 + k - 1), 0.0_wp)
          zk_b(k) = 0.0_wp
        end do
        if (has_s) then
          do k = 1, nb; s_b(k) = max(sigma(i1 + k - 1), 0.0_wp); end do
        else
          s_b(1:nb) = 0.0_wp
        end if
        if (has_t) then
          do k = 1, nb; t_b(k) = max(tau(i1 + k - 1), 0.0_wp); end do
        else
          t_b(1:nb) = 0.0_wp
        end if
        if (ideriv == 1) then
          vr_b(1:nb) = 0.0_wp; vs_b(1:nb) = 0.0_wp; vt_b(1:nb) = 0.0_wp
        end if

        if (x_id > 0) then
          do k = 1, nb
            rx_b(k) = 0.5_wp  * r_b(k)
            sx_b(k) = 0.25_wp * s_b(k)
            tx_b(k) = 0.5_wp  * t_b(k)
          end do
          call eval_x_spin_batch_01(x_id, ideriv, nb, rx_b(1:nb), sx_b(1:nb), tx_b(1:nb), &
              zk_b(1:nb), vr_b(1:nb), vs_b(1:nb), vt_b(1:nb))
          do k = 1, nb; zk_b(k) = 2.0_wp * zk_b(k); end do
          if (ideriv == 1) then
            do k = 1, nb; vs_b(k) = 0.5_wp * vs_b(k); end do
          end if
        end if

        if (c_id > 0) then
          call eval_c_rks_batch_01(c_id, ideriv, nb, r_b(1:nb), s_b(1:nb), t_b(1:nb), &
              zk_b(1:nb), vr_b(1:nb), vs_b(1:nb), vt_b(1:nb))
        end if

        if (want_zk) zk(i1:i2) = zk_b(1:nb)
        if (ideriv == 1) then
          if (want_vr) vrho(i1:i2)   = vr_b(1:nb)
          if (want_vs) vsigma(i1:i2) = vs_b(1:nb)
          if (want_vt) vtau(i1:i2)   = vt_b(1:nb)
        end if
      end do
    else
      ! Compact 2nd-order forward-mode AD path (ideriv = 2)
      do i = 1, npt
        r_i = max(rho(i), 0.0_wp)
        if (has_s) then; s_i = max(sigma(i), 0.0_wp); else; s_i = 0.0_wp; end if
        if (has_t) then; t_i = max(tau(i),   0.0_wp); else; t_i = 0.0_wp; end if
        res = j3_const(0.0_wp)
        if (x_id > 0) res = res + scale_x_spin_to_rks(j3_eval_x_spin(x_id, 0.5_wp*r_i, 0.25_wp*s_i, 0.5_wp*t_i))
        if (c_id > 0) res = res + j3_eval_c_constz(c_id, 0, r_i, s_i, t_i)
        if (want_zk) zk(i)     = res%v
        if (want_vr) vrho(i)   = res%g(1)
        if (want_vs) vsigma(i) = res%g(2)
        if (want_vt) vtau(i)   = res%g(3)
        if (present(v2rho2))     v2rho2(i)     = res%h(1)
        if (present(v2rhosigma)) v2rhosigma(i) = res%h(2)
        if (present(v2rhotau))   v2rhotau(i)   = res%h(3)
        if (present(v2sigma2))   v2sigma2(i)   = res%h(4)
        if (present(v2sigmatau)) v2sigmatau(i) = res%h(5)
        if (present(v2tau2))     v2tau2(i)     = res%h(6)
      end do
    end if
  end subroutine DFTxc_eval_rks

  !-----------------------------------------------------------------------------
  ! DFTxc_eval_uks: Batched open-shell (UKS) XC functional evaluation over
  !   npt grid points.
  !   Inputs : func_id, ideriv (0, 1, or 2), npt, rhoa(npt), rhob(npt),
  !            optional sigmaaa, sigmaab, sigmabb, taua, taub.
  !   Outputs: optional zk(npt) = f_xc energy density per unit volume,
  !            optional 1st derivatives (vrhoa..vtaub),
  !            optional 2nd derivatives (v2rhoa2..v2taub2; 28 components).
  !-----------------------------------------------------------------------------
  pure subroutine DFTxc_eval_uks(func_id, ideriv, npt, rhoa, rhob, sigmaaa, sigmaab, sigmabb, taua, taub, &
      zk, vrhoa, vrhob, vsigmaaa, vsigmaab, vsigmabb, vtaua, vtaub, &
      v2rhoa2, v2rhoab, v2rhob2, &
      v2rhoasigmaaa, v2rhoasigmaab, v2rhoasigmabb, &
      v2rhobsigmaaa, v2rhobsigmaab, v2rhobsigmabb, &
      v2rhoataua, v2rhoataub, v2rhobtaua, v2rhobtaub, &
      v2sigmaaa2, v2sigmaaaab, v2sigmaaabb, v2sigmaab2, v2sigmaabbb, v2sigmabb2, &
      v2sigmaaataua, v2sigmaaataub, v2sigmaabtaua, v2sigmaabtaub, v2sigmabbtaua, v2sigmabbtaub, &
      v2taua2, v2tauab, v2taub2)
    integer,  intent(in) :: func_id, ideriv, npt
    real(wp), intent(in) :: rhoa(npt), rhob(npt)
    real(wp), intent(in),  optional :: sigmaaa(npt), sigmaab(npt), sigmabb(npt), taua(npt), taub(npt)
    real(wp), intent(out), optional :: zk(npt)
    real(wp), intent(out), optional :: vrhoa(npt), vrhob(npt)
    real(wp), intent(out), optional :: vsigmaaa(npt), vsigmaab(npt), vsigmabb(npt)
    real(wp), intent(out), optional :: vtaua(npt), vtaub(npt)
    real(wp), intent(out), optional :: v2rhoa2(npt), v2rhoab(npt), v2rhob2(npt)
    real(wp), intent(out), optional :: v2rhoasigmaaa(npt), v2rhoasigmaab(npt), v2rhoasigmabb(npt)
    real(wp), intent(out), optional :: v2rhobsigmaaa(npt), v2rhobsigmaab(npt), v2rhobsigmabb(npt)
    real(wp), intent(out), optional :: v2rhoataua(npt), v2rhoataub(npt), v2rhobtaua(npt), v2rhobtaub(npt)
    real(wp), intent(out), optional :: v2sigmaaa2(npt), v2sigmaaaab(npt), v2sigmaaabb(npt)
    real(wp), intent(out), optional :: v2sigmaab2(npt), v2sigmaabbb(npt), v2sigmabb2(npt)
    real(wp), intent(out), optional :: v2sigmaaataua(npt), v2sigmaaataub(npt), v2sigmaabtaua(npt)
    real(wp), intent(out), optional :: v2sigmaabtaub(npt), v2sigmabbtaua(npt), v2sigmabbtaub(npt)
    real(wp), intent(out), optional :: v2taua2(npt), v2tauab(npt), v2taub2(npt)

    integer, parameter :: XC_BLK = 128
    integer  :: x_id, c_id, i, i1, i2, nb, k
    real(wp) :: ra_i, rb_i, saa_i, sab_i, sbb_i, ta_i, tb_i
    real(wp) :: ra_b(XC_BLK), rb_b(XC_BLK), saa_b(XC_BLK), sab_b(XC_BLK), sbb_b(XC_BLK)
    real(wp) :: ta_b(XC_BLK), tb_b(XC_BLK)
    real(wp) :: zk_b(XC_BLK), vra_b(XC_BLK), vrb_b(XC_BLK)
    real(wp) :: vsaa_b(XC_BLK), vsab_b(XC_BLK), vsbb_b(XC_BLK), vta_b(XC_BLK), vtb_b(XC_BLK)
    type(j7) :: res
    logical  :: has_saa, has_sab, has_sbb, has_ta, has_tb

    if (npt <= 0) return
    call decompose_xc_id(func_id, x_id, c_id)
    has_saa = present(sigmaaa); has_sab = present(sigmaab); has_sbb = present(sigmabb)
    has_ta  = present(taua);    has_tb  = present(taub)

    if (ideriv <= 1) then
      ! Fast L1-cache-blocked vectorized flat analytical path (ideriv = 0 or 1)
      do i1 = 1, npt, XC_BLK
        i2 = min(i1 + XC_BLK - 1, npt)
        nb = i2 - i1 + 1
        do k = 1, nb
          ra_b(k) = max(rhoa(i1 + k - 1), 0.0_wp)
          rb_b(k) = max(rhob(i1 + k - 1), 0.0_wp)
          zk_b(k) = 0.0_wp
        end do
        if (has_saa) then; do k = 1, nb; saa_b(k) = max(sigmaaa(i1 + k - 1), 0.0_wp); end do; else; saa_b(1:nb) = 0.0_wp; end if
        if (has_sab) then; do k = 1, nb; sab_b(k) = sigmaab(i1 + k - 1);              end do; else; sab_b(1:nb) = 0.0_wp; end if
        if (has_sbb) then; do k = 1, nb; sbb_b(k) = max(sigmabb(i1 + k - 1), 0.0_wp); end do; else; sbb_b(1:nb) = 0.0_wp; end if
        if (has_ta)  then; do k = 1, nb; ta_b(k)  = max(taua(i1 + k - 1), 0.0_wp);    end do; else; ta_b(1:nb)  = 0.0_wp; end if
        if (has_tb)  then; do k = 1, nb; tb_b(k)  = max(taub(i1 + k - 1), 0.0_wp);    end do; else; tb_b(1:nb)  = 0.0_wp; end if
        if (ideriv == 1) then
          vra_b(1:nb)  = 0.0_wp; vrb_b(1:nb)  = 0.0_wp
          vsaa_b(1:nb) = 0.0_wp; vsab_b(1:nb) = 0.0_wp; vsbb_b(1:nb) = 0.0_wp
          vta_b(1:nb)  = 0.0_wp; vtb_b(1:nb)  = 0.0_wp
        end if

        if (x_id > 0) then
          call eval_x_spin_batch_01(x_id, ideriv, nb, ra_b(1:nb), saa_b(1:nb), ta_b(1:nb), &
              zk_b(1:nb), vra_b(1:nb), vsaa_b(1:nb), vta_b(1:nb))
          call eval_x_spin_batch_01(x_id, ideriv, nb, rb_b(1:nb), sbb_b(1:nb), tb_b(1:nb), &
              zk_b(1:nb), vrb_b(1:nb), vsbb_b(1:nb), vtb_b(1:nb))
        end if

        if (c_id > 0) then
          call eval_c_uks_batch_01(c_id, ideriv, nb, ra_b(1:nb), rb_b(1:nb), &
              saa_b(1:nb), sab_b(1:nb), sbb_b(1:nb), ta_b(1:nb), tb_b(1:nb), &
              zk_b(1:nb), vra_b(1:nb), vrb_b(1:nb), vsaa_b(1:nb), vsab_b(1:nb), vsbb_b(1:nb), &
              vta_b(1:nb), vtb_b(1:nb))
        end if

        if (present(zk)) zk(i1:i2) = zk_b(1:nb)
        if (ideriv == 1) then
          if (present(vrhoa))    vrhoa(i1:i2)    = vra_b(1:nb)
          if (present(vrhob))    vrhob(i1:i2)    = vrb_b(1:nb)
          if (present(vsigmaaa)) vsigmaaa(i1:i2) = vsaa_b(1:nb)
          if (present(vsigmaab)) vsigmaab(i1:i2) = vsab_b(1:nb)
          if (present(vsigmabb)) vsigmabb(i1:i2) = vsbb_b(1:nb)
          if (present(vtaua))    vtaua(i1:i2)    = vta_b(1:nb)
          if (present(vtaub))    vtaub(i1:i2)    = vtb_b(1:nb)
        end if
      end do
    else
      ! Compact 2nd-order forward-mode AD path (ideriv = 2)
      do i = 1, npt
        ra_i = max(rhoa(i), 0.0_wp)
        rb_i = max(rhob(i), 0.0_wp)
        if (has_saa) then; saa_i = max(sigmaaa(i), 0.0_wp); else; saa_i = 0.0_wp; end if
        if (has_sab) then; sab_i = sigmaab(i);              else; sab_i = 0.0_wp; end if
        if (has_sbb) then; sbb_i = max(sigmabb(i), 0.0_wp); else; sbb_i = 0.0_wp; end if
        if (has_ta)  then; ta_i  = max(taua(i), 0.0_wp);    else; ta_i  = 0.0_wp; end if
        if (has_tb)  then; tb_i  = max(taub(i), 0.0_wp);    else; tb_i  = 0.0_wp; end if
        res = j7_const(0.0_wp)
        if (x_id > 0) then
          res = res + j3_to_j7_spin(j3_eval_x_spin(x_id, ra_i, saa_i, ta_i), 1) &
                    + j3_to_j7_spin(j3_eval_x_spin(x_id, rb_i, sbb_i, tb_i), 2)
        end if
        if (c_id > 0) then
          res = res + j7_eval_c_uks(c_id, ra_i, rb_i, saa_i, sab_i, sbb_i, ta_i, tb_i)
        end if
        if (present(zk))       zk(i)       = res%v
        if (present(vrhoa))    vrhoa(i)    = res%g(1)
        if (present(vrhob))    vrhob(i)    = res%g(2)
        if (present(vsigmaaa)) vsigmaaa(i) = res%g(3)
        if (present(vsigmaab)) vsigmaab(i) = res%g(4)
        if (present(vsigmabb)) vsigmabb(i) = res%g(5)
        if (present(vtaua))    vtaua(i)    = res%g(6)
        if (present(vtaub))    vtaub(i)    = res%g(7)
        ! Upper triangle of 7x7 symmetric Hessian:
        ! Row 1 (rhoa): 1..7, Row 2 (rhob): 8..13, Row 3 (saa): 14..18,
        ! Row 4 (sab): 19..22, Row 5 (sbb): 23..25, Row 6 (taua): 26..27, Row 7 (taub): 28
        if (present(v2rhoa2))       v2rhoa2(i)       = res%h(1)
        if (present(v2rhoab))       v2rhoab(i)       = res%h(2)
        if (present(v2rhoasigmaaa)) v2rhoasigmaaa(i) = res%h(3)
        if (present(v2rhoasigmaab)) v2rhoasigmaab(i) = res%h(4)
        if (present(v2rhoasigmabb)) v2rhoasigmabb(i) = res%h(5)
        if (present(v2rhoataua))    v2rhoataua(i)    = res%h(6)
        if (present(v2rhoataub))    v2rhoataub(i)    = res%h(7)
        if (present(v2rhob2))       v2rhob2(i)       = res%h(8)
        if (present(v2rhobsigmaaa)) v2rhobsigmaaa(i) = res%h(9)
        if (present(v2rhobsigmaab)) v2rhobsigmaab(i) = res%h(10)
        if (present(v2rhobsigmabb)) v2rhobsigmabb(i) = res%h(11)
        if (present(v2rhobtaua))    v2rhobtaua(i)    = res%h(12)
        if (present(v2rhobtaub))    v2rhobtaub(i)    = res%h(13)
        if (present(v2sigmaaa2))    v2sigmaaa2(i)    = res%h(14)
        if (present(v2sigmaaaab))   v2sigmaaaab(i)   = res%h(15)
        if (present(v2sigmaaabb))   v2sigmaaabb(i)   = res%h(16)
        if (present(v2sigmaaataua)) v2sigmaaataua(i) = res%h(17)
        if (present(v2sigmaaataub)) v2sigmaaataub(i) = res%h(18)
        if (present(v2sigmaab2))    v2sigmaab2(i)    = res%h(19)
        if (present(v2sigmaabbb))   v2sigmaabbb(i)   = res%h(20)
        if (present(v2sigmaabtaua)) v2sigmaabtaua(i) = res%h(21)
        if (present(v2sigmaabtaub)) v2sigmaabtaub(i) = res%h(22)
        if (present(v2sigmabb2))    v2sigmabb2(i)    = res%h(23)
        if (present(v2sigmabbtaua)) v2sigmabbtaua(i) = res%h(24)
        if (present(v2sigmabbtaub)) v2sigmabbtaub(i) = res%h(25)
        if (present(v2taua2))       v2taua2(i)       = res%h(26)
        if (present(v2tauab))       v2tauab(i)       = res%h(27)
        if (present(v2taub2))       v2taub2(i)       = res%h(28)
      end do
    end if
  end subroutine DFTxc_eval_uks

  !-----------------------------------------------------------------------------
  ! DFTxc_point_rks: Single-point closed-shell (RKS) scalar convenience wrapper.
  !   Calls the same fast analytical path for ideriv = 0, 1 directly with n=1
  !   (avoiding block-buffer overhead) and j3 AD for ideriv = 2.
  !-----------------------------------------------------------------------------
  pure subroutine DFTxc_point_rks(func_id, ideriv, rho, sigma, tau, &
      zk, vrho, vsigma, vtau, &
      v2rho2, v2rhosigma, v2rhotau, v2sigma2, v2sigmatau, v2tau2)
    integer,  intent(in) :: func_id, ideriv
    real(wp), intent(in) :: rho
    real(wp), intent(in),  optional :: sigma, tau
    real(wp), intent(out), optional :: zk
    real(wp), intent(out), optional :: vrho, vsigma, vtau
    real(wp), intent(out), optional :: v2rho2, v2rhosigma, v2rhotau, v2sigma2, v2sigmatau, v2tau2

    integer  :: x_id, c_id
    real(wp) :: r1(1), s1(1), t1(1), rx1(1), sx1(1), tx1(1)
    real(wp) :: z1(1), vr1(1), vs1(1), vt1(1)
    type(j3) :: res

    call decompose_xc_id(func_id, x_id, c_id)
    r1(1) = max(rho, 0.0_wp)
    if (present(sigma)) then; s1(1) = max(sigma, 0.0_wp); else; s1(1) = 0.0_wp; end if
    if (present(tau))   then; t1(1) = max(tau,   0.0_wp); else; t1(1) = 0.0_wp; end if

    if (ideriv <= 1) then
      z1(1) = 0.0_wp; vr1(1) = 0.0_wp; vs1(1) = 0.0_wp; vt1(1) = 0.0_wp
      if (x_id > 0) then
        rx1(1) = 0.5_wp * r1(1); sx1(1) = 0.25_wp * s1(1); tx1(1) = 0.5_wp * t1(1)
        call eval_x_spin_batch_01(x_id, ideriv, 1, rx1, sx1, tx1, z1, vr1, vs1, vt1)
        z1(1) = 2.0_wp * z1(1)
        if (ideriv == 1) vs1(1) = 0.5_wp * vs1(1)
      end if
      if (c_id > 0) call eval_c_rks_batch_01(c_id, ideriv, 1, r1, s1, t1, z1, vr1, vs1, vt1)
      if (present(zk)) zk = z1(1)
      if (ideriv == 1) then
        if (present(vrho))   vrho   = vr1(1)
        if (present(vsigma)) vsigma = vs1(1)
        if (present(vtau))   vtau   = vt1(1)
      end if
    else
      res = j3_const(0.0_wp)
      if (x_id > 0) res = res + scale_x_spin_to_rks(j3_eval_x_spin(x_id, 0.5_wp*r1(1), 0.25_wp*s1(1), 0.5_wp*t1(1)))
      if (c_id > 0) res = res + j3_eval_c_constz(c_id, 0, r1(1), s1(1), t1(1))
      if (present(zk))         zk         = res%v
      if (present(vrho))       vrho       = res%g(1)
      if (present(vsigma))     vsigma     = res%g(2)
      if (present(vtau))       vtau       = res%g(3)
      if (present(v2rho2))     v2rho2     = res%h(1)
      if (present(v2rhosigma)) v2rhosigma = res%h(2)
      if (present(v2rhotau))   v2rhotau   = res%h(3)
      if (present(v2sigma2))   v2sigma2   = res%h(4)
      if (present(v2sigmatau)) v2sigmatau = res%h(5)
      if (present(v2tau2))     v2tau2     = res%h(6)
    end if
  end subroutine DFTxc_point_rks

  !-----------------------------------------------------------------------------
  ! DFTxc_point_uks: Single-point open-shell (UKS) scalar convenience wrapper.
  !   Calls the same fast analytical path for ideriv = 0, 1 directly with n=1
  !   and j7 AD for ideriv = 2.
  !-----------------------------------------------------------------------------
  pure subroutine DFTxc_point_uks(func_id, ideriv, rhoa, rhob, sigmaaa, sigmaab, sigmabb, taua, taub, &
      zk, vrhoa, vrhob, vsigmaaa, vsigmaab, vsigmabb, vtaua, vtaub, &
      v2rhoa2, v2rhoab, v2rhob2, &
      v2rhoasigmaaa, v2rhoasigmaab, v2rhoasigmabb, &
      v2rhobsigmaaa, v2rhobsigmaab, v2rhobsigmabb, &
      v2rhoataua, v2rhoataub, v2rhobtaua, v2rhobtaub, &
      v2sigmaaa2, v2sigmaaaab, v2sigmaaabb, v2sigmaab2, v2sigmaabbb, v2sigmabb2, &
      v2sigmaaataua, v2sigmaaataub, v2sigmaabtaua, v2sigmaabtaub, v2sigmabbtaua, v2sigmabbtaub, &
      v2taua2, v2tauab, v2taub2)
    integer,  intent(in) :: func_id, ideriv
    real(wp), intent(in) :: rhoa, rhob
    real(wp), intent(in),  optional :: sigmaaa, sigmaab, sigmabb, taua, taub
    real(wp), intent(out), optional :: zk
    real(wp), intent(out), optional :: vrhoa, vrhob, vsigmaaa, vsigmaab, vsigmabb, vtaua, vtaub
    real(wp), intent(out), optional :: v2rhoa2, v2rhoab, v2rhob2
    real(wp), intent(out), optional :: v2rhoasigmaaa, v2rhoasigmaab, v2rhoasigmabb
    real(wp), intent(out), optional :: v2rhobsigmaaa, v2rhobsigmaab, v2rhobsigmabb
    real(wp), intent(out), optional :: v2rhoataua, v2rhoataub, v2rhobtaua, v2rhobtaub
    real(wp), intent(out), optional :: v2sigmaaa2, v2sigmaaaab, v2sigmaaabb, v2sigmaab2, v2sigmaabbb, v2sigmabb2
    real(wp), intent(out), optional :: v2sigmaaataua, v2sigmaaataub, v2sigmaabtaua, v2sigmaabtaub, v2sigmabbtaua, v2sigmabbtaub
    real(wp), intent(out), optional :: v2taua2, v2tauab, v2taub2

    integer  :: x_id, c_id
    real(wp) :: ra1(1), rb1(1), saa1(1), sab1(1), sbb1(1), ta1(1), tb1(1)
    real(wp) :: z1(1), vra(1), vrb(1), vsaa(1), vsab(1), vsbb(1), vta(1), vtb(1)
    type(j7) :: res

    call decompose_xc_id(func_id, x_id, c_id)
    ra1(1) = max(rhoa, 0.0_wp); rb1(1) = max(rhob, 0.0_wp)
    if (present(sigmaaa)) then; saa1(1) = max(sigmaaa, 0.0_wp); else; saa1(1) = 0.0_wp; end if
    if (present(sigmaab)) then; sab1(1) = sigmaab;              else; sab1(1) = 0.0_wp; end if
    if (present(sigmabb)) then; sbb1(1) = max(sigmabb, 0.0_wp); else; sbb1(1) = 0.0_wp; end if
    if (present(taua))    then; ta1(1)  = max(taua, 0.0_wp);    else; ta1(1)  = 0.0_wp; end if
    if (present(taub))    then; tb1(1)  = max(taub, 0.0_wp);    else; tb1(1)  = 0.0_wp; end if

    if (ideriv <= 1) then
      z1(1) = 0.0_wp; vra(1) = 0.0_wp; vrb(1) = 0.0_wp
      vsaa(1) = 0.0_wp; vsab(1) = 0.0_wp; vsbb(1) = 0.0_wp; vta(1) = 0.0_wp; vtb(1) = 0.0_wp
      if (x_id > 0) then
        call eval_x_spin_batch_01(x_id, ideriv, 1, ra1, saa1, ta1, z1, vra, vsaa, vta)
        call eval_x_spin_batch_01(x_id, ideriv, 1, rb1, sbb1, tb1, z1, vrb, vsbb, vtb)
      end if
      if (c_id > 0) then
        call eval_c_uks_batch_01(c_id, ideriv, 1, ra1, rb1, saa1, sab1, sbb1, ta1, tb1, &
            z1, vra, vrb, vsaa, vsab, vsbb, vta, vtb)
      end if
      if (present(zk)) zk = z1(1)
      if (ideriv == 1) then
        if (present(vrhoa))    vrhoa    = vra(1)
        if (present(vrhob))    vrhob    = vrb(1)
        if (present(vsigmaaa)) vsigmaaa = vsaa(1)
        if (present(vsigmaab)) vsigmaab = vsab(1)
        if (present(vsigmabb)) vsigmabb = vsbb(1)
        if (present(vtaua))    vtaua    = vta(1)
        if (present(vtaub))    vtaub    = vtb(1)
      end if
    else
      res = j7_const(0.0_wp)
      if (x_id > 0) then
        res = res + j3_to_j7_spin(j3_eval_x_spin(x_id, ra1(1), saa1(1), ta1(1)), 1) &
                  + j3_to_j7_spin(j3_eval_x_spin(x_id, rb1(1), sbb1(1), tb1(1)), 2)
      end if
      if (c_id > 0) then
        res = res + j7_eval_c_uks(c_id, ra1(1), rb1(1), saa1(1), sab1(1), sbb1(1), ta1(1), tb1(1))
      end if
      if (present(zk))            zk            = res%v
      if (present(vrhoa))         vrhoa         = res%g(1)
      if (present(vrhob))         vrhob         = res%g(2)
      if (present(vsigmaaa))      vsigmaaa      = res%g(3)
      if (present(vsigmaab))      vsigmaab      = res%g(4)
      if (present(vsigmabb))      vsigmabb      = res%g(5)
      if (present(vtaua))         vtaua         = res%g(6)
      if (present(vtaub))         vtaub         = res%g(7)
      if (present(v2rhoa2))       v2rhoa2       = res%h(1)
      if (present(v2rhoab))       v2rhoab       = res%h(2)
      if (present(v2rhoasigmaaa)) v2rhoasigmaaa = res%h(3)
      if (present(v2rhoasigmaab)) v2rhoasigmaab = res%h(4)
      if (present(v2rhoasigmabb)) v2rhoasigmabb = res%h(5)
      if (present(v2rhoataua))    v2rhoataua    = res%h(6)
      if (present(v2rhoataub))    v2rhoataub    = res%h(7)
      if (present(v2rhob2))       v2rhob2       = res%h(8)
      if (present(v2rhobsigmaaa)) v2rhobsigmaaa = res%h(9)
      if (present(v2rhobsigmaab)) v2rhobsigmaab = res%h(10)
      if (present(v2rhobsigmabb)) v2rhobsigmabb = res%h(11)
      if (present(v2rhobtaua))    v2rhobtaua    = res%h(12)
      if (present(v2rhobtaub))    v2rhobtaub    = res%h(13)
      if (present(v2sigmaaa2))    v2sigmaaa2    = res%h(14)
      if (present(v2sigmaaaab))   v2sigmaaaab   = res%h(15)
      if (present(v2sigmaaabb))   v2sigmaaabb   = res%h(16)
      if (present(v2sigmaaataua)) v2sigmaaataua = res%h(17)
      if (present(v2sigmaaataub)) v2sigmaaataub = res%h(18)
      if (present(v2sigmaab2))    v2sigmaab2    = res%h(19)
      if (present(v2sigmaabbb))   v2sigmaabbb   = res%h(20)
      if (present(v2sigmaabtaua)) v2sigmaabtaua = res%h(21)
      if (present(v2sigmaabtaub)) v2sigmaabtaub = res%h(22)
      if (present(v2sigmabb2))    v2sigmabb2    = res%h(23)
      if (present(v2sigmabbtaua)) v2sigmabbtaua = res%h(24)
      if (present(v2sigmabbtaub)) v2sigmabbtaub = res%h(25)
      if (present(v2taua2))       v2taua2       = res%h(26)
      if (present(v2tauab))       v2tauab       = res%h(27)
      if (present(v2taub2))       v2taub2       = res%h(28)
    end if
  end subroutine DFTxc_point_uks

end module DFTxc
