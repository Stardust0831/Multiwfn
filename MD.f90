!!==============================================================================
!! Microsolvation Cluster Generator via Periodic NPT MD (Rigid Solvents)
!!
!! Generates low-energy explicit microsolvation clusters (rigidly frozen solute
!! + nearby rigid solvent molecules selected by minimum solvent-solute atom
!! distance cutoff, solute-solvent pairwise interaction energy threshold, or
!! fixed closest/strongest molecule count) using a self-contained periodic NPT
!! molecular dynamics engine followed by whole-box periodic inherent-structure
!! quenching, ranking by solute-solvent interaction energy, and direct cluster
!! extraction (preserving full 360-degree solvation without vacuum collapse).
!!
!! Key Physics & Numerical Components:
!!   - Solute model   : Rigidly frozen solute with GAFF2 LJ parameters (loaded
!!                      dynamically from data/gaff2.dat) + automatic UFF Table I
!!                      LJ fallback, and Auto (.chg/.pqr -> ABCG2 -> EEQBC) or
!!                      manual ABCG2 / EEQBC / QEq / external .chg/.pqr charges.
!!   - Solvent model  : Rigid 3-site OPC3 water (default), 12 built-in common
!!                      organic solvents (MeOH, EtOH, MeCN, DMSO, Acetone, DMF,
!!                      THF, DCM, CHCl3, CCl4, Benzene, Toluene; GAFF2 + ABCG2
!!                      with experimental dielectric eps_rf), or any custom
!!                      rigid solvent file (.xyz/.mol2/.chg/.pqr).
!!   - Periodic MD    : Orthogonal box around principal-axis aligned solute,
!!                      finite-dielectric Reaction Field (conducting limit for
!!                      water), multi-site LJ 12-6 + analytical isotropic
!!                      dispersion tail correction, molecule-COM Verlet neighbor
!!                      list, symplectic Dullweber-Leimkuhler-McLachlan (DLM)
!!                      rigid-body BAOAB Langevin thermostat, and isotropic
!!                      Monte Carlo (MC) barostat.
!!   - Box Quenching  : Whole-box periodic rigid-body 6-DOF L-BFGS optimization
!!     & Extraction     (C1 force-shifted multi-site LJ + force-shifted RF,
!!                      OpenMP-parallel across frames), ranked by strongest
!!                      solute-solvent interaction energy E_ss(box), deduplicated
!!                      via permutation-invariant solvent COM RMSD, extracted
!!                      directly without vacuum collapse, and transformed back
!!                      to exact original solute coordinates.
!!
!! Pure Fortran 2008 compliant, OpenMP safe.
!!==============================================================================

module md_solvater_mod
use iso_fortran_env, only: int64
use forcefield_mod
!$ use omp_lib
implicit none

!!---- Unit conversions & physical constants (Length: A, Energy: kcal/mol,
!!     Mass: amu, Time: ps, Temperature: K, Pressure: atm)
real(wp), parameter :: F2ACC_MD        = 418.4_wp
real(wp), parameter :: KE2KCAL_MD      = 1.0_wp / 418.4_wp
real(wp), parameter :: KB_KCAL_MD      = 1.98720425864083D-3
real(wp), parameter :: ATM_A3_TO_KCAL  = 1.4583972606764D-5
real(wp), parameter :: DENS_NA_CONV    = 0.602214076_wp
real(wp), parameter :: TWO_SIXTH_MD    = 1.122462048309373_wp

!!---- OPC3 rigid water model parameters (Izadi & Onufriev, JCP 145, 074501, 2016)
real(wp), parameter :: OPC3_ROH        = 0.97888_wp
real(wp), parameter :: OPC3_ANG_DEG    = 109.47_wp
real(wp), parameter :: OPC3_QO         = -0.89517_wp
real(wp), parameter :: OPC3_QH         =  0.447585_wp
real(wp), parameter :: OPC3_SIG_O      = 3.17427_wp
real(wp), parameter :: OPC3_RSTAR_O    = 0.5_wp * TWO_SIXTH_MD * OPC3_SIG_O
real(wp), parameter :: OPC3_EPS_O      = 0.163406_wp
real(wp), parameter :: OPC3_MO         = 15.9994_wp
real(wp), parameter :: OPC3_MH         = 1.00794_wp

integer, parameter :: N_BUILTIN_SOLVENTS = 13

!!---- xoshiro256** PRNG state
type :: rng_state_t
    integer(int64) :: s(4) = 0_int64
    logical :: has_spare = .false.
    real(wp) :: spare = 0.0_wp
end type rng_state_t

!!---- Control settings for microsolvation MD
type :: solv_ctrl_t
    integer :: isolv_id          = 1          ! 1=Water(OPC3), 2..13=Built-in organic, 14=Custom file
    character(len=260) :: custom_slv_file = ""
    real(wp) :: custom_slv_eps_rf = 20.0_wp   ! Static dielectric for custom solvent (<=0 -> inf)
    integer :: ichg_mode         = 1          ! 1=Auto, 2=ABCG2, 3=EEQBC, 4=QEq, 5=External file
    integer :: chgnet_int        = 0          ! Integer net charge of solute
    character(len=260) :: ext_chg_file = ""
    integer :: iext_mode         = 1          ! 1=dist<=d_cut [Def], 2=Closest N, 3=E_i<=-E_cut, 4=Strongest N, 5=Series
    real(wp) :: dist_cut_ang     = 5.00_wp    ! Min solvent-atom to solute-atom distance cutoff (A)
    real(wp) :: ecut_kcal        = 3.50_wp    ! Attractive solute-solvent energy threshold E_cut (kcal/mol)
    integer :: nslv_fixed        = 20         ! Fixed solvent count when iext_mode == 2 or 4
    integer :: nser_beg          = 1          ! Start solvent count when iext_mode == 5
    integer :: nser_end          = 10         ! End solvent count when iext_mode == 5
    integer :: nser_step         = 1          ! Spacing of solvent counts when iext_mode == 5
    real(wp) :: t_total_ps       = 100.0_wp   ! Total NPT MD duration (ps)
    real(wp) :: t_eq_ps          = 20.0_wp    ! Equilibration duration discarded (ps)
    real(wp) :: dt_ps            = 0.002_wp   ! Timestep (ps; 2.0 fs)
    real(wp) :: temp_k           = 298.15_wp  ! Target temperature (K)
    real(wp) :: press_atm        = 1.0_wp     ! Target pressure (atm)
    real(wp) :: gamma_ps         = 2.0_wp     ! Langevin friction (ps^-1)
    real(wp) :: rcut_ang         = 9.0_wp     ! Nonbonded cutoff (9.0 A water, 10.0 A organic)
    real(wp) :: rskin_ang        = 0.8_wp     ! Verlet neighbor-list skin (A)
    real(wp) :: pad_ang          = 8.0_wp     ! Solvent box padding around solute per side (A)
    integer :: nbaro_step        = 25         ! Steps between MC barostat volume moves
    integer :: nsample           = 25         ! Number of evenly spaced production frames
    integer :: nexport           = 10         ! Maximum top distinct clusters exported
    real(wp) :: dedup_de         = 0.05_wp    ! Energy tolerance for duplicate check (kcal/mol)
    real(wp) :: dedup_rmsd       = 0.15_wp    ! Solvent COM RMSD tolerance for duplicates (A)
    integer :: rng_seed          = 12345      ! Deterministic default seed (0 = clock seed)
    integer :: iout_mode         = 2          ! 1=Separate cluster_1.xyz.., 2=Single traj.xyz
    logical :: save_md_traj      = .false.
    character(len=260) :: out_file     = "traj.xyz"
    character(len=260) :: out_prefix   = "cluster_"
    character(len=260) :: md_traj_file = "md.pdb"
    integer :: nthr              = 1
    logical :: verbose           = .true.
end type solv_ctrl_t

!!---- Prepared frozen-solute model (GAFF2 + UFF LJ fallback + charges + PCA frame)
type :: solute_param_t
    integer :: nsol = 0
    integer, allocatable :: eleidx(:)
    real(wp), allocatable :: xyz_orig(:,:)    ! Original input coordinates (A)
    real(wp), allocatable :: xyz_box(:,:)     ! Principal-axis centered coords (A)
    real(wp) :: com_orig(3) = 0.0_wp          ! Original geometric center (A)
    real(wp) :: rot_pca(3, 3) = 0.0_wp        ! Proper rotation: x_orig = com_orig + rot_pca * x_box
    real(wp) :: span_box(3) = 0.0_wp          ! Solute bounding-box spans in PCA frame (A)
    character(len=2), allocatable :: atype(:)
    character(len=5), allocatable :: lj_src(:)
    real(wp), allocatable :: vdw_rstar(:)     ! A (Rmin/2)
    real(wp), allocatable :: vdw_eps(:)       ! kcal/mol
    real(wp), allocatable :: q_atm(:)         ! Partial charges (e)
    character(len=64) :: chg_label = ""
    character(len=260) :: dat_path = ""
    integer :: n_gaff2 = 0, n_uff = 0
end type solute_param_t

!!---- General rigid solvent model + precomputed pairwise interaction tables
type :: solvent_model_t
    integer :: isolv_id = 1
    character(len=40) :: name = "Water (OPC3)"
    character(len=3)  :: resname = "WAT"
    character(len=64) :: chg_label = "OPC3"
    character(len=260) :: src_file = ""
    integer :: nsite = 0
    integer :: n_rot_dof = 3                  ! 0=monoatomic, 2=linear, 3=nonlinear
    integer :: n_dof = 6                      ! 3 + n_rot_dof
    integer :: n_gaff2 = 0, n_uff = 0
    real(wp) :: mol_mass = 0.0_wp             ! Total molecular mass (amu)
    real(wp) :: inv_mass = 0.0_wp             ! 1 / mol_mass
    real(wp) :: inertia(3) = 0.0_wp           ! Principal moments (amu * A^2), I1 >= I2 >= I3
    real(wp) :: inv_inertia(3) = 0.0_wp       ! 1 / I_k (0 for zero axes)
    real(wp) :: rmol = 0.0_wp                 ! Max site distance from COM (A)
    real(wp) :: rho_init = 0.997_wp           ! Target packing density (g/cm^3)
    real(wp) :: eps_rf = 0.0_wp               ! Static dielectric (<=0 or >1e6 -> inf)
    real(wp) :: rcut_def = 9.0_wp             ! Default nonbonded cutoff (A)
    integer, allocatable :: eleidx(:)                 ! (nsite)
    character(len=2), allocatable :: atype(:)         ! (nsite)
    character(len=5), allocatable :: lj_src(:)        ! (nsite)
    character(len=4), allocatable :: pdb_aname(:)     ! (nsite)
    real(wp), allocatable :: body_xyz(:,:)            ! (3, nsite) principal-inertia COM frame
    real(wp), allocatable :: site_mass(:)             ! (nsite)
    real(wp), allocatable :: q_site(:)                ! (nsite)
    real(wp), allocatable :: vdw_rstar(:)             ! (nsite)
    real(wp), allocatable :: vdw_eps(:)               ! (nsite)
    ! Solvent-solvent pairwise tables (nsite, nsite)
    real(wp), allocatable :: ss_eps4(:,:)
    real(wp), allocatable :: ss_sig6(:,:)
    real(wp), allocatable :: ss_qij(:,:)
    logical, allocatable :: ss_has_lj(:,:)
    logical, allocatable :: ss_has_q(:,:)
    ! Solute-solvent pairwise tables (nsol, nsite)
    integer :: pair_nsol = 0
    real(wp), allocatable :: sw_eps4(:,:)
    real(wp), allocatable :: sw_sig6(:,:)
    real(wp), allocatable :: sw_rmin(:,:)
    real(wp), allocatable :: sw_qij(:,:)
    logical, allocatable :: sw_has_lj(:,:)
    logical, allocatable :: sw_has_q(:,:)
end type solvent_model_t

!!---- Cached MD production snapshots (rigid COM + orientation) & final box state
type :: md_cache_t
    logical :: valid = .false.
    logical :: quenched = .false.
    integer :: nslv = 0
    integer :: nsite = 0
    integer :: nsnap = 0
    integer :: nmd_frames = 0
    real(wp) :: boxL_fin(3) = 0.0_wp
    real(wp), allocatable :: com_fin(:,:)             ! (3, nslv) in PCA frame (A)
    real(wp), allocatable :: rot_fin(:,:,:)           ! (3, 3, nslv)
    real(wp), allocatable :: boxL_snap(:,:)           ! (3, nsnap)
    real(wp), allocatable :: t_snap(:)                ! (nsnap) simulation time (ps)
    real(wp), allocatable :: com_snap(:,:,:)          ! (3, nslv, nsnap)
    real(wp), allocatable :: rot_snap(:,:,:,:)        ! (3, 3, nslv, nsnap)
    real(wp), allocatable :: e_ss_box(:)              ! (nsnap) quenched box E_sol-slv
    real(wp), allocatable :: e_tot_box(:)             ! (nsnap) quenched box total energy
    real(wp), allocatable :: grms_box(:)              ! (nsnap) quenched box RMS gradient
    integer, allocatable :: iter_box(:)               ! (nsnap) L-BFGS iterations per box
    real(wp) :: avg_temp = 0.0_wp
    real(wp) :: avg_dens = 0.0_wp
    real(wp) :: avg_epot = 0.0_wp
    real(wp) :: baro_acc = 0.0_wp
end type md_cache_t

!!---- Extracted & deduplicated cluster results (in exact original coordinate frame)
type :: cluster_res_t
    integer :: nsite      = 0
    integer :: nslv_max   = 0
    integer :: nslv_best  = 0
    integer :: ncut_min   = 0
    integer :: ncut_max   = 0
    integer :: ncut_avg   = 0
    integer :: n_raw      = 0
    integer :: n_kept     = 0
    integer :: n_dup      = 0
    integer, allocatable :: nslv_cl(:)                ! (n_kept) solvent count per cluster
    real(wp), allocatable :: e_ss_box(:)              ! (n_kept) quenched box E_sol-slv
    real(wp), allocatable :: e_ss_cl(:)               ! (n_kept) 0D cluster E_sol-slv
    real(wp), allocatable :: e_vv_cl(:)               ! (n_kept) 0D cluster E_slv-slv
    real(wp), allocatable :: t_ps(:)                  ! (n_kept) ps
    real(wp), allocatable :: grms_box(:)              ! (n_kept)
    integer, allocatable :: iter_box(:)               ! (n_kept)
    real(wp), allocatable :: e_weak_cl(:)             ! (n_kept) Weakest solvent E_i in cluster (Mode 5)
    real(wp), allocatable :: d_last_cl(:)             ! (n_kept) Min solute dist of weakest solvent (Mode 5)
    real(wp), allocatable :: r_slv_orig(:,:,:,:)      ! (3, nsite, nslv_max, n_kept) in orig frame
end type cluster_res_t

!!---- Molecule-COM Verlet neighbor list (CSR format)
type :: md_nblist_t
    integer :: nslv = 0
    integer :: n_vv = 0, n_sv = 0
    integer :: cap_vv = 0, cap_sv = 0
    integer, allocatable :: vv_off(:), vv_nbr(:)
    integer, allocatable :: sv_off(:), sv_nbr(:)
    real(wp), allocatable :: com_ref(:,:)
    real(wp) :: boxL_ref(3) = 0.0_wp
end type md_nblist_t

contains

!!==============================================================================
!! Section 1: PRNG (xoshiro256** + SplitMix64), Element Tables & Geometry Helpers
!!==============================================================================

subroutine rng_seed(rng, seed_in)
implicit none
type(rng_state_t), intent(out) :: rng
integer, intent(in) :: seed_in
integer(int64) :: z, x
integer :: i, clk
if (seed_in == 0) then
    call system_clock(clk)
    x = int(clk, int64) + 1013904223_int64
else
    x = int(seed_in, int64)
end if
do i = 1, 4
    x = x + (-7046029254386353131_int64)
    z = x
    z = ieor(z, ishft(z, -30)) * (-4658895280553007687_int64)
    z = ieor(z, ishft(z, -27)) * (-7723592293110705685_int64)
    rng%s(i) = ieor(z, ishft(z, -31))
end do
rng%has_spare = .false.
rng%spare = 0.0_wp
end subroutine rng_seed


real(wp) function rng_u01(rng) result(u)
implicit none
type(rng_state_t), intent(inout) :: rng
integer(int64) :: res, t, r5
r5 = rng%s(2) * 5_int64
res = ior(ishft(r5, 7), ishft(r5, -57)) * 9_int64
t = ishft(rng%s(2), 17)
rng%s(3) = ieor(rng%s(3), rng%s(1))
rng%s(4) = ieor(rng%s(4), rng%s(2))
rng%s(2) = ieor(rng%s(2), rng%s(3))
rng%s(1) = ieor(rng%s(1), rng%s(4))
rng%s(3) = ieor(rng%s(3), t)
rng%s(4) = ior(ishft(rng%s(4), 45), ishft(rng%s(4), -19))
u = real(ishft(res, -11), wp) * (1.0_wp / 9007199254740992.0_wp)
end function rng_u01


real(wp) function rng_gauss(rng) result(g)
implicit none
type(rng_state_t), intent(inout) :: rng
real(wp) :: u1, u2, mag, ang
if (rng%has_spare) then
    g = rng%spare
    rng%has_spare = .false.
    return
end if
do
    u1 = rng_u01(rng)
    if (u1 > 1.0D-15) exit
end do
u2 = rng_u01(rng)
mag = sqrt(-2.0_wp * log(u1))
ang = twopi_ff * u2
g = mag * cos(ang)
rng%spare = mag * sin(ang)
rng%has_spare = .true.
end function rng_gauss


subroutine random_rot_mat(rng, R)
implicit none
type(rng_state_t), intent(inout) :: rng
real(wp), intent(out) :: R(3, 3)
real(wp) :: u1, u2, u3, s1, s2, q0, q1, q2, q3
u1 = rng_u01(rng)
u2 = twopi_ff * rng_u01(rng)
u3 = twopi_ff * rng_u01(rng)
s1 = sqrt(max(0.0_wp, 1.0_wp - u1))
s2 = sqrt(max(0.0_wp, u1))
q0 = s1 * sin(u2); q1 = s1 * cos(u2)
q2 = s2 * sin(u3); q3 = s2 * cos(u3)
R(1, 1) = 1.0_wp - 2.0_wp * (q2*q2 + q3*q3)
R(1, 2) = 2.0_wp * (q1*q2 - q0*q3)
R(1, 3) = 2.0_wp * (q1*q3 + q0*q2)
R(2, 1) = 2.0_wp * (q1*q2 + q0*q3)
R(2, 2) = 1.0_wp - 2.0_wp * (q1*q1 + q3*q3)
R(2, 3) = 2.0_wp * (q2*q3 - q0*q1)
R(3, 1) = 2.0_wp * (q1*q3 - q0*q2)
R(3, 2) = 2.0_wp * (q2*q3 + q0*q1)
R(3, 3) = 1.0_wp - 2.0_wp * (q1*q1 + q2*q2)
end subroutine random_rot_mat


pure character(len=2) function md_elem_sym(z) result(sym)
implicit none
integer, intent(in) :: z
character(len=2), parameter :: SYM_TAB(0:103) = (/ &
    "Bq","H ","He", &
    "Li","Be","B ","C ","N ","O ","F ","Ne", &
    "Na","Mg","Al","Si","P ","S ","Cl","Ar", &
    "K ","Ca","Sc","Ti","V ","Cr","Mn","Fe","Co","Ni","Cu","Zn","Ga","Ge","As","Se","Br","Kr", &
    "Rb","Sr","Y ","Zr","Nb","Mo","Tc","Ru","Rh","Pd","Ag","Cd","In","Sn","Sb","Te","I ","Xe", &
    "Cs","Ba","La","Ce","Pr","Nd","Pm","Sm","Eu","Gd","Tb","Dy","Ho","Er","Tm","Yb","Lu", &
    "Hf","Ta","W ","Re","Os","Ir","Pt","Au","Hg","Tl","Pb","Bi","Po","At","Rn", &
    "Fr","Ra","Ac","Th","Pa","U ","Np","Pu","Am","Cm","Bk","Cf","Es","Fm","Md","No","Lr" /)
if (z >= 0 .and. z <= 103) then
    sym = SYM_TAB(z)
else
    sym = "??"
end if
end function md_elem_sym


pure real(wp) function elem_mass_amu(z) result(m)
implicit none
integer, intent(in) :: z
real(wp), parameter :: MASS_TAB(103) = (/ &
      1.00794_wp,   4.00260_wp,   6.94100_wp,   9.01218_wp,  10.81100_wp, &
     12.01070_wp,  14.00670_wp,  15.99940_wp,  18.99840_wp,  20.17970_wp, &
     22.98977_wp,  24.30500_wp,  26.98154_wp,  28.08550_wp,  30.97376_wp, &
     32.06500_wp,  35.45300_wp,  39.94800_wp,  39.09830_wp,  40.07800_wp, &
     44.95591_wp,  47.86700_wp,  50.94150_wp,  51.99610_wp,  54.93804_wp, &
     55.84500_wp,  58.93319_wp,  58.69340_wp,  63.54600_wp,  65.38000_wp, &
     69.72300_wp,  72.64000_wp,  74.92160_wp,  78.96000_wp,  79.90400_wp, &
     83.79800_wp,  85.46780_wp,  87.62000_wp,  88.90585_wp,  91.22400_wp, &
     92.90638_wp,  95.96000_wp,  98.00000_wp, 101.07000_wp, 102.90550_wp, &
    106.42000_wp, 107.86820_wp, 112.41100_wp, 114.81800_wp, 118.71000_wp, &
    121.76000_wp, 127.60000_wp, 126.90447_wp, 131.29300_wp, 132.90545_wp, &
    137.32700_wp, 138.90547_wp, 140.11600_wp, 140.90765_wp, 144.24200_wp, &
    145.00000_wp, 150.36000_wp, 151.96400_wp, 157.25000_wp, 158.92535_wp, &
    162.50000_wp, 164.93032_wp, 167.25900_wp, 168.93421_wp, 173.05400_wp, &
    174.96680_wp, 178.49000_wp, 180.94788_wp, 183.84000_wp, 186.20700_wp, &
    190.23000_wp, 192.21700_wp, 195.08400_wp, 196.96657_wp, 200.59000_wp, &
    204.38330_wp, 207.20000_wp, 208.98040_wp, 209.00000_wp, 210.00000_wp, &
    222.00000_wp, 223.00000_wp, 226.00000_wp, 227.00000_wp, 232.03806_wp, &
    231.03588_wp, 238.02891_wp, 237.00000_wp, 244.00000_wp, 243.00000_wp, &
    247.00000_wp, 247.00000_wp, 251.00000_wp, 252.00000_wp, 257.00000_wp, &
    258.00000_wp, 259.00000_wp, 262.00000_wp /)
if (z >= 1 .and. z <= 103) then
    m = MASS_TAB(z)
else
    m = 12.0107_wp
end if
end function elem_mass_amu


pure integer function md_sym_to_z(tok_in, allow_prefix_strip) result(z_out)
implicit none
character(len=*), intent(in) :: tok_in
logical, intent(in) :: allow_prefix_strip
character(len=16) :: s, alpha
character(len=2) :: cand, ref
integer :: i, ic, n, ios, iz, dot_pos

z_out = 0
s = adjustl(tok_in)
if (len_trim(s) == 0) return

! Support integer atomic number directly
read(s, *, iostat=ios) iz
if (ios == 0) then
    if (iz >= 1 .and. iz <= 103) then
        z_out = iz
        return
    end if
end if

! Trim at '.' (e.g. mol2 atom types C.ar, O.2, N.am)
dot_pos = index(s, ".")
if (dot_pos > 1) s = s(1:dot_pos - 1)

! Extract leading letters (skipping leading digits if present in PDB/PQR names like 1HB)
alpha = ""
n = 0
do i = 1, len_trim(s)
    ic = iachar(s(i:i))
    if ((ic >= iachar('A') .and. ic <= iachar('Z')) .or. (ic >= iachar('a') .and. ic <= iachar('z'))) then
        n = n + 1
        if (n <= 16) alpha(n:n) = s(i:i)
    else if (n > 0) then
        exit
    end if
end do
if (n == 0) return

! Exact case-insensitive match for 1- or 2-letter symbol
if (n <= 2) then
    cand = "  "
    cand(1:1) = to_upper_ch(alpha(1:1))
    if (n == 2) cand(2:2) = to_lower_ch(alpha(2:2))
    do iz = 1, 103
        ref = md_elem_sym(iz)
        if (cand == ref) then
            z_out = iz
            return
        end if
    end do
end if

! Fallback for PDB/PQR atom names like OW, HW1, CL1, C1 (try 2-letter exact case then 1-letter)
if (allow_prefix_strip) then
    if (n >= 2) then
        cand = alpha(1:2)
        do iz = 1, 103
            if (cand == md_elem_sym(iz)) then
                z_out = iz
                return
            end if
        end do
        ! Uppercase 2-letter common halides/metals (CL, BR, NA, MG, FE, ZN, PT)
        cand(1:1) = to_upper_ch(alpha(1:1))
        cand(2:2) = to_lower_ch(alpha(2:2))
        if (cand == "Cl" .or. cand == "Br" .or. cand == "Si" .or. cand == "Se" .or. &
            cand == "Na" .or. cand == "Mg" .or. cand == "Al" .or. cand == "Fe" .or. &
            cand == "Cu" .or. cand == "Zn" .or. cand == "Pt" .or. cand == "Pd") then
            do iz = 1, 103
                if (cand == md_elem_sym(iz)) then
                    z_out = iz
                    return
                end if
            end do
        end if
    end if
    cand = to_upper_ch(alpha(1:1)) // " "
    do iz = 1, 103
        if (cand == md_elem_sym(iz)) then
            z_out = iz
            return
        end if
    end do
end if

contains
    pure character(len=1) function to_upper_ch(c)
    character(len=1), intent(in) :: c
    integer :: k
    k = iachar(c)
    if (k >= iachar('a') .and. k <= iachar('z')) then
        to_upper_ch = achar(k - 32)
    else
        to_upper_ch = c
    end if
    end function to_upper_ch

    pure character(len=1) function to_lower_ch(c)
    character(len=1), intent(in) :: c
    integer :: k
    k = iachar(c)
    if (k >= iachar('A') .and. k <= iachar('Z')) then
        to_lower_ch = achar(k + 32)
    else
        to_lower_ch = c
    end if
    end function to_lower_ch
end function md_sym_to_z


pure subroutine rodrigues_mat(w, R)
implicit none
real(wp), intent(in) :: w(3)
real(wp), intent(out) :: R(3, 3)
real(wp) :: th2, th, a, b, wx, wy, wz
wx = w(1); wy = w(2); wz = w(3)
th2 = wx*wx + wy*wy + wz*wz
if (th2 < 1.0D-12) then
    a = 1.0_wp - th2 / 6.0_wp
    b = 0.5_wp - th2 / 24.0_wp
else
    th = sqrt(th2)
    a = sin(th) / th
    b = (1.0_wp - cos(th)) / th2
end if
R(1, 1) = 1.0_wp - b * (wy*wy + wz*wz)
R(1, 2) = -a * wz + b * wx * wy
R(1, 3) =  a * wy + b * wx * wz
R(2, 1) =  a * wz + b * wx * wy
R(2, 2) = 1.0_wp - b * (wx*wx + wz*wz)
R(2, 3) = -a * wx + b * wy * wz
R(3, 1) = -a * wy + b * wx * wz
R(3, 2) =  a * wx + b * wy * wz
R(3, 3) = 1.0_wp - b * (wx*wx + wy*wy)
end subroutine rodrigues_mat


pure subroutine reorth_rot3(R)
implicit none
real(wp), intent(inout) :: R(3, 3)
real(wp) :: n1, n2, d12
n1 = sqrt(dot_product(R(:, 1), R(:, 1)))
if (n1 > 1.0D-15) R(:, 1) = R(:, 1) / n1
d12 = dot_product(R(:, 1), R(:, 2))
R(:, 2) = R(:, 2) - d12 * R(:, 1)
n2 = sqrt(dot_product(R(:, 2), R(:, 2)))
if (n2 > 1.0D-15) R(:, 2) = R(:, 2) / n2
R(:, 3) = cross3(R(:, 1), R(:, 2))
end subroutine reorth_rot3


pure subroutine rf_constants(rcut, eps_rf, k_rf, c_rf, g_rf_c)
implicit none
real(wp), intent(in) :: rcut, eps_rf
real(wp), intent(out) :: k_rf, c_rf, g_rf_c
real(wp) :: inv_rc, inv_rc2, inv_rc3, denom
inv_rc  = 1.0_wp / rcut
inv_rc2 = inv_rc * inv_rc
inv_rc3 = inv_rc2 * inv_rc
if (eps_rf <= 0.0_wp .or. eps_rf > 1.0D6) then
    k_rf   = 0.5_wp * inv_rc3
    c_rf   = 1.5_wp * inv_rc
    g_rf_c = 0.0_wp
else
    denom  = 2.0_wp * eps_rf + 1.0_wp
    k_rf   = ((eps_rf - 1.0_wp) / denom) * inv_rc3
    c_rf   = (3.0_wp * eps_rf / denom) * inv_rc
    g_rf_c = -(3.0_wp / denom) * inv_rc2
end if
end subroutine rf_constants


subroutine solute_free(sol)
implicit none
type(solute_param_t), intent(inout) :: sol
sol%nsol = 0; sol%n_gaff2 = 0; sol%n_uff = 0
if (allocated(sol%eleidx))    deallocate(sol%eleidx)
if (allocated(sol%xyz_orig))  deallocate(sol%xyz_orig)
if (allocated(sol%xyz_box))   deallocate(sol%xyz_box)
if (allocated(sol%atype))     deallocate(sol%atype)
if (allocated(sol%lj_src))    deallocate(sol%lj_src)
if (allocated(sol%vdw_rstar)) deallocate(sol%vdw_rstar)
if (allocated(sol%vdw_eps))   deallocate(sol%vdw_eps)
if (allocated(sol%q_atm))     deallocate(sol%q_atm)
end subroutine solute_free


subroutine solvent_free(slv)
implicit none
type(solvent_model_t), intent(inout) :: slv
slv%nsite = 0; slv%n_gaff2 = 0; slv%n_uff = 0; slv%pair_nsol = 0
if (allocated(slv%eleidx))    deallocate(slv%eleidx)
if (allocated(slv%atype))     deallocate(slv%atype)
if (allocated(slv%lj_src))    deallocate(slv%lj_src)
if (allocated(slv%pdb_aname)) deallocate(slv%pdb_aname)
if (allocated(slv%body_xyz))  deallocate(slv%body_xyz)
if (allocated(slv%site_mass)) deallocate(slv%site_mass)
if (allocated(slv%q_site))    deallocate(slv%q_site)
if (allocated(slv%vdw_rstar)) deallocate(slv%vdw_rstar)
if (allocated(slv%vdw_eps))   deallocate(slv%vdw_eps)
if (allocated(slv%ss_eps4))   deallocate(slv%ss_eps4)
if (allocated(slv%ss_sig6))   deallocate(slv%ss_sig6)
if (allocated(slv%ss_qij))    deallocate(slv%ss_qij)
if (allocated(slv%ss_has_lj)) deallocate(slv%ss_has_lj)
if (allocated(slv%ss_has_q))  deallocate(slv%ss_has_q)
if (allocated(slv%sw_eps4))   deallocate(slv%sw_eps4)
if (allocated(slv%sw_sig6))   deallocate(slv%sw_sig6)
if (allocated(slv%sw_rmin))   deallocate(slv%sw_rmin)
if (allocated(slv%sw_qij))    deallocate(slv%sw_qij)
if (allocated(slv%sw_has_lj)) deallocate(slv%sw_has_lj)
if (allocated(slv%sw_has_q))  deallocate(slv%sw_has_q)
end subroutine solvent_free


subroutine md_cache_free(cache)
implicit none
type(md_cache_t), intent(inout) :: cache
cache%valid = .false.; cache%quenched = .false.
cache%nslv = 0; cache%nsite = 0; cache%nsnap = 0; cache%nmd_frames = 0
if (allocated(cache%com_fin))   deallocate(cache%com_fin)
if (allocated(cache%rot_fin))   deallocate(cache%rot_fin)
if (allocated(cache%boxL_snap)) deallocate(cache%boxL_snap)
if (allocated(cache%t_snap))    deallocate(cache%t_snap)
if (allocated(cache%com_snap))  deallocate(cache%com_snap)
if (allocated(cache%rot_snap))  deallocate(cache%rot_snap)
if (allocated(cache%e_ss_box))  deallocate(cache%e_ss_box)
if (allocated(cache%e_tot_box)) deallocate(cache%e_tot_box)
if (allocated(cache%grms_box))  deallocate(cache%grms_box)
if (allocated(cache%iter_box))  deallocate(cache%iter_box)
end subroutine md_cache_free


subroutine cluster_res_free(cres)
implicit none
type(cluster_res_t), intent(inout) :: cres
cres%nsite = 0; cres%nslv_max = 0; cres%nslv_best = 0
cres%n_raw = 0; cres%n_kept = 0; cres%n_dup = 0
if (allocated(cres%nslv_cl))    deallocate(cres%nslv_cl)
if (allocated(cres%e_ss_box))   deallocate(cres%e_ss_box)
if (allocated(cres%e_ss_cl))    deallocate(cres%e_ss_cl)
if (allocated(cres%e_vv_cl))    deallocate(cres%e_vv_cl)
if (allocated(cres%t_ps))       deallocate(cres%t_ps)
if (allocated(cres%grms_box))   deallocate(cres%grms_box)
if (allocated(cres%iter_box))   deallocate(cres%iter_box)
if (allocated(cres%e_weak_cl))  deallocate(cres%e_weak_cl)
if (allocated(cres%d_last_cl))  deallocate(cres%d_last_cl)
if (allocated(cres%r_slv_orig)) deallocate(cres%r_slv_orig)
end subroutine cluster_res_free


subroutine nblist_free(nb)
implicit none
type(md_nblist_t), intent(inout) :: nb
nb%nslv = 0; nb%n_vv = 0; nb%n_sv = 0; nb%cap_vv = 0; nb%cap_sv = 0
if (allocated(nb%vv_off))  deallocate(nb%vv_off)
if (allocated(nb%vv_nbr))  deallocate(nb%vv_nbr)
if (allocated(nb%sv_off))  deallocate(nb%sv_off)
if (allocated(nb%sv_nbr))  deallocate(nb%sv_nbr)
if (allocated(nb%com_ref)) deallocate(nb%com_ref)
end subroutine nblist_free


!!==============================================================================
!! Section 2: Solute Parameterization (GAFF2 + UFF LJ Fallback + Charges + PCA)
!!==============================================================================

subroutine load_external_chg_pqr(fname, nsol, q_out, ierr)
implicit none
character(len=*), intent(in) :: fname
integer, intent(in) :: nsol
real(wp), intent(out) :: q_out(nsol)
integer, intent(out) :: ierr
integer :: iu, ios, i, lfn, natm_found
character(len=256) :: line
character(len=16) :: tok1
character(len=8) :: ext4
real(wp) :: x_d, y_d, z_d, q_d
logical :: is_pqr, exists

ierr = 0; q_out = 0.0_wp
inquire(file=trim(fname), exist=exists)
if (.not. exists) then; ierr = 1; return; end if

lfn = len_trim(fname)
is_pqr = .false.
if (lfn >= 4) then
    ext4 = fname(lfn-3:lfn)
    if (ext4 == ".pqr" .or. ext4 == ".PQR") is_pqr = .true.
end if

open(newunit=iu, file=trim(fname), status="old", action="read", iostat=ios)
if (ios /= 0) then; ierr = 1; return; end if

if (is_pqr) then
    natm_found = 0
    do
        read(iu, "(a)", iostat=ios) line
        if (ios /= 0) exit
        if (len_trim(line) < 55) cycle
        if (line(1:6) == "ATOM  " .or. line(1:6) == "HETATM") then
            natm_found = natm_found + 1
            if (natm_found <= nsol) then
                read(line(55:min(len_trim(line), 76)), *, iostat=ios) q_d
                if (ios /= 0) then; close(iu); ierr = 2; return; end if
                q_out(natm_found) = q_d
            end if
        end if
    end do
    close(iu)
    if (natm_found /= nsol) ierr = 3
else
    i = 0
    do
        read(iu, "(a)", iostat=ios) line
        if (ios /= 0) exit
        if (len_trim(line) == 0) cycle
        read(line, *, iostat=ios) tok1, x_d, y_d, z_d, q_d
        if (ios /= 0) then; close(iu); ierr = 2; return; end if
        i = i + 1
        if (i <= nsol) q_out(i) = q_d
    end do
    close(iu)
    if (i /= nsol) ierr = 3
end if
end subroutine load_external_chg_pqr


subroutine solute_build_params(nsol, eleidx, xyz_bohr, use_conn_in, conn_dim, conn_in, &
                               has_loaded_chg, q_loaded, ctrl, sol, ierr)
implicit none
integer, intent(in) :: nsol, eleidx(nsol), conn_dim
real(wp), intent(in) :: xyz_bohr(3, nsol), q_loaded(nsol)
logical, intent(in) :: use_conn_in, has_loaded_chg
integer(2), intent(in) :: conn_in(conn_dim, conn_dim)
type(solv_ctrl_t), intent(in) :: ctrl
type(solute_param_t), intent(out) :: sol
integer, intent(out) :: ierr

integer, parameter :: MAXELE_PG = 150
type(gaff_param_db_t) :: db
type(uff_ptype_t) :: uff_tab(N_UFF_TYPES)
character(len=260) :: dat_path
logical :: found_dat, scf_ok, try_bcc, use_eeqbc
integer :: i, j, k, nbond, tid, ierr_loc, info_eig, ncyc_q, ncl_q
real(wp) :: cell_zero(3, 3), cov(3, 3), evals(3), work_eig(32), det_r
real(wp) :: dx(3), xmin(3), xmax(3), rlam_e, chieq_q
character(len=2), allocatable :: atypes(:)
integer, allocatable :: b_i(:), b_j(:), b_shift(:,:), bo_kek(:), fchg(:)
logical, allocatable :: clamped_q(:)
integer :: nparm_q(MAXELE_PG)
real(wp) :: chi_q(MAXELE_PG), j_q(MAXELE_PG), r_q(MAXELE_PG), qmin_q(MAXELE_PG), qmax_q(MAXELE_PG)
real(wp) :: e_chi(MAXELE_PG), e_eta(MAXELE_PG), e_rad(MAXELE_PG), e_kcn(MAXELE_PG)
real(wp) :: e_kqc(MAXELE_PG), e_kqe(MAXELE_PG), e_cap(MAXELE_PG), e_rcov(MAXELE_PG)
real(wp) :: e_acn(MAXELE_PG), e_en(MAXELE_PG)

call solute_free(sol)
ierr = 0
if (nsol <= 0) then; ierr = 1; return; end if
do i = 1, nsol
    if (eleidx(i) < 1 .or. eleidx(i) > 103) then; ierr = 1; return; end if
end do

call gaff_find_dat_file(2, dat_path, found_dat)
if (.not. found_dat) then; ierr = 10; return; end if
call gaff_load_dat(trim(dat_path), db, ierr_loc)
if (ierr_loc /= 0) then; ierr = 10; return; end if
call uff_load_table(uff_tab)

cell_zero = 0.0_wp
allocate(atypes(nsol))
call gaff_assign_atom_types_core(2, nsol, eleidx, xyz_bohr, 0, cell_zero, &
                                 use_conn_in, conn_dim, conn_in, ctrl%chgnet_int, atypes, ierr_loc, &
                                 nbond_out=nbond, b_i_out=b_i, b_j_out=b_j, &
                                 b_shift_out=b_shift, bo_kek_out=bo_kek, fchg_out=fchg)
if (ierr_loc == 2) then
    call gaff_free_db(db); deallocate(atypes); ierr = 2; return
else if (ierr_loc /= 0) then
    atypes = "DU"; nbond = 0
    if (allocated(b_i))     deallocate(b_i)
    if (allocated(b_j))     deallocate(b_j)
    if (allocated(b_shift)) deallocate(b_shift)
    if (allocated(bo_kek))  deallocate(bo_kek)
    if (allocated(fchg))    deallocate(fchg)
    allocate(b_i(1), b_j(1), b_shift(3, 1), bo_kek(1), fchg(nsol))
    b_i = 0; b_j = 0; b_shift = 0; bo_kek = 1; fchg = 0
end if

sol%nsol = nsol
sol%dat_path = trim(dat_path)
allocate(sol%eleidx(nsol), sol%xyz_orig(3, nsol), sol%xyz_box(3, nsol))
allocate(sol%atype(nsol), sol%lj_src(nsol), sol%vdw_rstar(nsol), sol%vdw_eps(nsol), sol%q_atm(nsol))

sol%eleidx = eleidx
sol%xyz_orig = xyz_bohr * b2a_ff
sol%n_gaff2 = 0; sol%n_uff = 0

do i = 1, nsol
    tid = gaff_type_id(db, atypes(i))
    if (tid > 0) then
        if (db%has_vdw(tid)) then
            sol%atype(i) = atypes(i)
            sol%lj_src(i) = "GAFF2"
            sol%vdw_rstar(i) = db%vdw_rstar(tid)
            sol%vdw_eps(i) = db%vdw_eps(tid)
            sol%n_gaff2 = sol%n_gaff2 + 1
            cycle
        end if
    end if
    sol%atype(i) = md_elem_sym(eleidx(i))
    sol%lj_src(i) = "UFF  "
    sol%vdw_rstar(i) = 1.9_wp
    sol%vdw_eps(i) = 0.05_wp
    do k = 1, N_UFF_TYPES
        if (uff_tab(k)%z == eleidx(i)) then
            sol%vdw_rstar(i) = 0.5_wp * uff_tab(k)%x1
            sol%vdw_eps(i) = uff_tab(k)%D1
            exit
        end if
    end do
    sol%n_uff = sol%n_uff + 1
end do
call gaff_free_db(db)

sol%q_atm = 0.0_wp
use_eeqbc = .false.
select case (ctrl%ichg_mode)
case (1)
    if (has_loaded_chg) then
        sol%q_atm = q_loaded
        sol%chg_label = "Loaded from input .chg/.pqr"
    else
        try_bcc = (sol%n_uff == 0)
        if (try_bcc) then
            call gaff_compute_bcc_charges(2, nsol, eleidx, xyz_bohr, 0, cell_zero, &
                                          nbond, b_i, b_j, b_shift, bo_kek, fchg, &
                                          ctrl%chgnet_int, sol%q_atm, scf_ok, ierr_loc)
            if (ierr_loc == 0 .and. scf_ok) then
                sol%chg_label = "ABCG2 (auto)"
            else
                use_eeqbc = .true.
                sol%chg_label = "EEQBC (auto fallback from ABCG2)"
            end if
        else
            use_eeqbc = .true.
            sol%chg_label = "EEQBC (auto fallback for non-GAFF2 elements)"
        end if
    end if
case (2)
    call gaff_compute_bcc_charges(2, nsol, eleidx, xyz_bohr, 0, cell_zero, &
                                  nbond, b_i, b_j, b_shift, bo_kek, fchg, &
                                  ctrl%chgnet_int, sol%q_atm, scf_ok, ierr_loc)
    if (ierr_loc /= 0) then
        ierr = 3; deallocate(atypes, b_i, b_j, b_shift, bo_kek, fchg)
        call solute_free(sol); return
    end if
    if (scf_ok) then
        sol%chg_label = "ABCG2"
    else
        sol%chg_label = "ABCG2 (warning: AM1 SCF not fully converged)"
    end if
case (3)
    use_eeqbc = .true.; sol%chg_label = "EEQBC"
case (4)
    allocate(clamped_q(nsol))
    call genQEqparm(1, nparm_q, chi_q, j_q, r_q, qmin_q, qmax_q)
    call calcQEq_core(nsol, eleidx, xyz_bohr, MAXELE_PG, nparm_q, chi_q, j_q, r_q, &
                      qmin_q, qmax_q, real(ctrl%chgnet_int, wp), 0.5_wp, 1.0_wp, 1, 1, 0, &
                      cell_zero, 200, 1.0D-6, b2a_ff, au2eV_ff, max(1, ctrl%nthr), 0, &
                      sol%q_atm, chieq_q, ncyc_q, clamped_q, ncl_q, ierr_loc)
    deallocate(clamped_q)
    if (ierr_loc /= 0) then
        ierr = 3; deallocate(atypes, b_i, b_j, b_shift, bo_kek, fchg)
        call solute_free(sol); return
    end if
    sol%chg_label = "QEq"
case (5)
    call load_external_chg_pqr(ctrl%ext_chg_file, nsol, sol%q_atm, ierr_loc)
    if (ierr_loc /= 0) then
        ierr = 3; deallocate(atypes, b_i, b_j, b_shift, bo_kek, fchg)
        call solute_free(sol); return
    end if
    sol%chg_label = "External file: " // trim(ctrl%ext_chg_file)
case default
    use_eeqbc = .true.; sol%chg_label = "EEQBC"
end select

if (use_eeqbc) then
    call genEEQBCparm(e_chi, e_eta, e_rad, e_kcn, e_kqc, e_kqe, e_cap, e_rcov, e_acn, e_en)
    call calcEEQBC_core(nsol, eleidx, xyz_bohr, MAXELE_PG, e_chi, e_eta, e_rad, &
                        e_kcn, e_kqc, e_kqe, e_cap, e_rcov, e_acn, e_en, &
                        real(ctrl%chgnet_int, wp), 0, cell_zero, max(1, ctrl%nthr), &
                        sol%q_atm, rlam_e, ierr_loc)
    if (ierr_loc /= 0) then
        ierr = 3; deallocate(atypes, b_i, b_j, b_shift, bo_kek, fchg)
        call solute_free(sol); return
    end if
end if
deallocate(atypes, b_i, b_j, b_shift, bo_kek, fchg)

! Principal-axis alignment (proper rotation det(R) = +1) to minimize box volume
sol%com_orig = sum(sol%xyz_orig, dim=2) / real(nsol, wp)
sol%rot_pca = 0.0_wp
sol%rot_pca(1, 1) = 1.0_wp; sol%rot_pca(2, 2) = 1.0_wp; sol%rot_pca(3, 3) = 1.0_wp

if (nsol >= 2) then
    cov = 0.0_wp
    do i = 1, nsol
        dx = sol%xyz_orig(:, i) - sol%com_orig
        do j = 1, 3
            do k = 1, 3
                cov(k, j) = cov(k, j) + dx(k) * dx(j)
            end do
        end do
    end do
    call dsyev('V', 'U', 3, cov, 3, evals, work_eig, 32, info_eig)
    if (info_eig == 0) then
        sol%rot_pca(:, 1) = cov(:, 3)
        sol%rot_pca(:, 2) = cov(:, 2)
        sol%rot_pca(:, 3) = cov(:, 1)
        det_r = dot_product(sol%rot_pca(:, 1), cross3(sol%rot_pca(:, 2), sol%rot_pca(:, 3)))
        if (det_r < 0.0_wp) sol%rot_pca(:, 3) = -sol%rot_pca(:, 3)
        call reorth_rot3(sol%rot_pca)
    end if
end if

do i = 1, nsol
    dx = sol%xyz_orig(:, i) - sol%com_orig
    sol%xyz_box(:, i) = matmul(transpose(sol%rot_pca), dx)
end do

xmin = minval(sol%xyz_box, dim=2)
xmax = maxval(sol%xyz_box, dim=2)
dx = 0.5_wp * (xmin + xmax)
do i = 1, nsol
    sol%xyz_box(:, i) = sol%xyz_box(:, i) - dx
end do
sol%com_orig = sol%com_orig + matmul(sol%rot_pca, dx)
sol%span_box = xmax - xmin
end subroutine solute_build_params


!!==============================================================================
!! Section 3: Rigid Solvent Library, Custom File Loader & Body-Frame Setup
!!==============================================================================

pure character(len=40) function builtin_solvent_name(id) result(nm)
implicit none
integer, intent(in) :: id
select case (id)
case (1);  nm = "Water (OPC3)"
case (2);  nm = "Methanol (MeOH)"
case (3);  nm = "Ethanol (EtOH)"
case (4);  nm = "Acetonitrile (MeCN)"
case (5);  nm = "Dimethyl sulfoxide (DMSO)"
case (6);  nm = "Acetone"
case (7);  nm = "N,N-Dimethylformamide (DMF)"
case (8);  nm = "Tetrahydrofuran (THF)"
case (9);  nm = "Dichloromethane (DCM)"
case (10); nm = "Chloroform (CHCl3)"
case (11); nm = "Carbon tetrachloride (CCl4)"
case (12); nm = "Benzene"
case (13); nm = "Toluene"
case default; nm = "Custom solvent"
end select
end function builtin_solvent_name


subroutine get_builtin_solvent_geom(id, nsite, ele, xyz, resname, rho_exp, eps_exp)
implicit none
integer, intent(in) :: id
integer, intent(out) :: nsite
integer, allocatable, intent(out) :: ele(:)
real(wp), allocatable, intent(out) :: xyz(:,:)
character(len=3), intent(out) :: resname
real(wp), intent(out) :: rho_exp, eps_exp
real(wp) :: half_ang, dy, dz

select case (id)
case (1) ! Water (OPC3)
    nsite = 3; resname = "WAT"; rho_exp = 0.997_wp; eps_exp = 0.0_wp ! conducting limit inf
    allocate(ele(nsite), xyz(3, nsite))
    ele = (/ 8, 1, 1 /)
    half_ang = 0.5_wp * OPC3_ANG_DEG * deg2rad_ff
    dy = OPC3_ROH * cos(half_ang)
    dz = OPC3_ROH * sin(half_ang)
    xyz(:, 1) = (/  0.0_wp,  0.0_wp, 0.0_wp /)
    xyz(:, 2) = (/ -dz,     -dy,     0.0_wp /)
    xyz(:, 3) = (/  dz,     -dy,     0.0_wp /)

case (2) ! Methanol (CH3OH)
    nsite = 6; resname = "MOH"; rho_exp = 0.787_wp; eps_exp = 32.6_wp
    allocate(ele(nsite), xyz(3, nsite))
    ele = (/ 6, 8, 1, 1, 1, 1 /)
    xyz(:, 1) = (/  0.000000_wp,  0.000000_wp,  0.000000_wp /)
    xyz(:, 2) = (/  1.425000_wp,  0.000000_wp,  0.000000_wp /)
    xyz(:, 3) = (/  1.731199_wp,  0.915132_wp,  0.000000_wp /)
    xyz(:, 4) = (/ -0.365000_wp, -1.032376_wp,  0.000000_wp /)
    xyz(:, 5) = (/ -0.365000_wp,  0.516188_wp,  0.894064_wp /)
    xyz(:, 6) = (/ -0.365000_wp,  0.516188_wp, -0.894064_wp /)

case (3) ! Ethanol (CH3CH2OH)
    nsite = 9; resname = "EOH"; rho_exp = 0.785_wp; eps_exp = 24.5_wp
    allocate(ele(nsite), xyz(3, nsite))
    ele = (/ 6, 6, 8, 1, 1, 1, 1, 1, 1 /)
    xyz(:, 1) = (/ -0.748000_wp,  0.015000_wp,  0.024000_wp /)
    xyz(:, 2) = (/  0.752000_wp, -0.029000_wp, -0.021000_wp /)
    xyz(:, 3) = (/  1.226000_wp,  1.298000_wp,  0.036000_wp /)
    xyz(:, 4) = (/ -1.148000_wp, -0.999000_wp, -0.020000_wp /)
    xyz(:, 5) = (/ -1.127000_wp,  0.547000_wp,  0.901000_wp /)
    xyz(:, 6) = (/ -1.119000_wp,  0.528000_wp, -0.869000_wp /)
    xyz(:, 7) = (/  1.124000_wp, -0.562000_wp, -0.903000_wp /)
    xyz(:, 8) = (/  1.132000_wp, -0.542000_wp,  0.868000_wp /)
    xyz(:, 9) = (/  2.189000_wp,  1.289000_wp,  0.012000_wp /)

case (4) ! Acetonitrile (CH3CN)
    nsite = 6; resname = "ACN"; rho_exp = 0.777_wp; eps_exp = 35.7_wp
    allocate(ele(nsite), xyz(3, nsite))
    ele = (/ 6, 6, 7, 1, 1, 1 /)
    xyz(:, 1) = (/  0.000000_wp,  0.000000_wp,  0.000000_wp /)
    xyz(:, 2) = (/  1.458000_wp,  0.000000_wp,  0.000000_wp /)
    xyz(:, 3) = (/  2.615000_wp,  0.000000_wp,  0.000000_wp /)
    xyz(:, 4) = (/ -0.370918_wp,  1.030264_wp,  0.000000_wp /)
    xyz(:, 5) = (/ -0.370918_wp, -0.515132_wp,  0.892235_wp /)
    xyz(:, 6) = (/ -0.370918_wp, -0.515132_wp, -0.892235_wp /)

case (5) ! Dimethyl sulfoxide (DMSO)
    nsite = 10; resname = "DMS"; rho_exp = 1.095_wp; eps_exp = 46.7_wp
    allocate(ele(nsite), xyz(3, nsite))
    ele = (/ 16, 8, 6, 6, 1, 1, 1, 1, 1, 1 /)
    xyz(:,  1) = (/  0.000000_wp,  0.000000_wp,  0.000000_wp /)
    xyz(:,  2) = (/  0.000000_wp,  0.000000_wp,  1.495000_wp /)
    xyz(:,  3) = (/  1.085933_wp,  1.351415_wp, -0.520123_wp /)
    xyz(:,  4) = (/  1.085933_wp, -1.351415_wp, -0.520123_wp /)
    xyz(:,  5) = (/  2.093097_wp,  1.180319_wp, -0.131541_wp /)
    xyz(:,  6) = (/  1.119377_wp,  1.393036_wp, -1.611818_wp /)
    xyz(:,  7) = (/  0.702015_wp,  2.298125_wp, -0.131541_wp /)
    xyz(:,  8) = (/  0.702015_wp, -2.298125_wp, -0.131541_wp /)
    xyz(:,  9) = (/  1.119377_wp, -1.393036_wp, -1.611818_wp /)
    xyz(:, 10) = (/  2.093097_wp, -1.180319_wp, -0.131541_wp /)

case (6) ! Acetone
    nsite = 10; resname = "ACE"; rho_exp = 0.785_wp; eps_exp = 20.5_wp
    allocate(ele(nsite), xyz(3, nsite))
    ele = (/ 6, 8, 6, 6, 1, 1, 1, 1, 1, 1 /)
    xyz(:,  1) = (/  0.000000_wp,  0.000000_wp,  0.000000_wp /)
    xyz(:,  2) = (/  1.215000_wp,  0.000000_wp,  0.000000_wp /)
    xyz(:,  3) = (/ -0.797214_wp,  1.288284_wp,  0.000000_wp /)
    xyz(:,  4) = (/ -0.797214_wp, -1.288284_wp,  0.000000_wp /)
    xyz(:,  5) = (/ -0.116309_wp,  2.145834_wp,  0.000000_wp /)
    xyz(:,  6) = (/ -1.430440_wp,  1.332625_wp, -0.892235_wp /)
    xyz(:,  7) = (/ -1.430440_wp,  1.332625_wp,  0.892235_wp /)
    xyz(:,  8) = (/ -0.116309_wp, -2.145834_wp,  0.000000_wp /)
    xyz(:,  9) = (/ -1.430440_wp, -1.332625_wp,  0.892235_wp /)
    xyz(:, 10) = (/ -1.430440_wp, -1.332625_wp, -0.892235_wp /)

case (7) ! N,N-Dimethylformamide (DMF)
    nsite = 12; resname = "DMF"; rho_exp = 0.944_wp; eps_exp = 37.2_wp
    allocate(ele(nsite), xyz(3, nsite))
    ele = (/ 6, 8, 1, 7, 6, 6, 1, 1, 1, 1, 1, 1 /)
    xyz(:,  1) = (/  0.000000_wp,  0.000000_wp,  0.000000_wp /)
    xyz(:,  2) = (/ -0.694414_wp,  1.010379_wp,  0.000000_wp /)
    xyz(:,  3) = (/ -0.439421_wp, -1.010600_wp,  0.000000_wp /)
    xyz(:,  4) = (/  1.355000_wp,  0.000000_wp,  0.000000_wp /)
    xyz(:,  5) = (/  2.102835_wp,  1.244607_wp,  0.000000_wp /)
    xyz(:,  6) = (/  2.081000_wp, -1.257469_wp,  0.000000_wp /)
    xyz(:,  7) = (/  3.176000_wp,  1.032115_wp,  0.000000_wp /)
    xyz(:,  8) = (/  1.852546_wp,  1.827326_wp, -0.891420_wp /)
    xyz(:,  9) = (/  1.852546_wp,  1.827326_wp,  0.891420_wp /)
    xyz(:, 10) = (/  3.157710_wp, -1.063738_wp,  0.000000_wp /)
    xyz(:, 11) = (/  1.820579_wp, -1.835731_wp,  0.891420_wp /)
    xyz(:, 12) = (/  1.820579_wp, -1.835731_wp, -0.891420_wp /)

case (8) ! Tetrahydrofuran (THF)
    nsite = 13; resname = "THF"; rho_exp = 0.883_wp; eps_exp = 7.43_wp
    allocate(ele(nsite), xyz(3, nsite))
    ele = (/ 8, 6, 6, 6, 6, 1, 1, 1, 1, 1, 1, 1, 1 /)
    xyz(:,  1) = (/  0.000000_wp,  1.249000_wp,  0.227000_wp /)
    xyz(:,  2) = (/  1.174000_wp,  0.464000_wp, -0.056000_wp /)
    xyz(:,  3) = (/  0.768000_wp, -0.993000_wp,  0.036000_wp /)
    xyz(:,  4) = (/ -0.768000_wp, -0.993000_wp,  0.036000_wp /)
    xyz(:,  5) = (/ -1.174000_wp,  0.464000_wp, -0.056000_wp /)
    xyz(:,  6) = (/  1.547000_wp,  0.722000_wp, -1.055000_wp /)
    xyz(:,  7) = (/  1.950000_wp,  0.706000_wp,  0.674000_wp /)
    xyz(:,  8) = (/  1.170000_wp, -1.551000_wp, -0.812000_wp /)
    xyz(:,  9) = (/  1.148000_wp, -1.448000_wp,  0.954000_wp /)
    xyz(:, 10) = (/ -1.170000_wp, -1.551000_wp, -0.812000_wp /)
    xyz(:, 11) = (/ -1.148000_wp, -1.448000_wp,  0.954000_wp /)
    xyz(:, 12) = (/ -1.547000_wp,  0.722000_wp, -1.055000_wp /)
    xyz(:, 13) = (/ -1.950000_wp,  0.706000_wp,  0.674000_wp /)

case (9) ! Dichloromethane (CH2Cl2)
    nsite = 5; resname = "DCM"; rho_exp = 1.316_wp; eps_exp = 8.93_wp
    allocate(ele(nsite), xyz(3, nsite))
    ele = (/ 6, 17, 17, 1, 1 /)
    xyz(:, 1) = (/  0.000000_wp,  0.000000_wp,  0.000000_wp /)
    xyz(:, 2) = (/  1.469055_wp,  0.000000_wp,  0.990890_wp /)
    xyz(:, 3) = (/ -1.469055_wp,  0.000000_wp,  0.990890_wp /)
    xyz(:, 4) = (/  0.000000_wp,  0.893130_wp, -0.619586_wp /)
    xyz(:, 5) = (/  0.000000_wp, -0.893130_wp, -0.619586_wp /)

case (10) ! Chloroform (CHCl3)
    nsite = 5; resname = "CLF"; rho_exp = 1.480_wp; eps_exp = 4.71_wp
    allocate(ele(nsite), xyz(3, nsite))
    ele = (/ 6, 1, 17, 17, 17 /)
    xyz(:, 1) = (/  0.000000_wp,  0.000000_wp,  0.000000_wp /)
    xyz(:, 2) = (/  0.000000_wp,  0.000000_wp,  1.085000_wp /)
    xyz(:, 3) = (/  1.684288_wp,  0.000000_wp, -0.534288_wp /)
    xyz(:, 4) = (/ -0.842144_wp,  1.458636_wp, -0.534288_wp /)
    xyz(:, 5) = (/ -0.842144_wp, -1.458636_wp, -0.534288_wp /)

case (11) ! Carbon tetrachloride (CCl4)
    nsite = 5; resname = "CCL"; rho_exp = 1.584_wp; eps_exp = 2.23_wp
    allocate(ele(nsite), xyz(3, nsite))
    ele = (/ 6, 17, 17, 17, 17 /)
    xyz(:, 1) = (/  0.000000_wp,  0.000000_wp,  0.000000_wp /)
    xyz(:, 2) = (/  1.020178_wp,  1.020178_wp,  1.020178_wp /)
    xyz(:, 3) = (/  1.020178_wp, -1.020178_wp, -1.020178_wp /)
    xyz(:, 4) = (/ -1.020178_wp,  1.020178_wp, -1.020178_wp /)
    xyz(:, 5) = (/ -1.020178_wp, -1.020178_wp,  1.020178_wp /)

case (12) ! Benzene (C6H6)
    nsite = 12; resname = "BNZ"; rho_exp = 0.874_wp; eps_exp = 2.27_wp
    allocate(ele(nsite), xyz(3, nsite))
    ele = (/ 6, 6, 6, 6, 6, 6, 1, 1, 1, 1, 1, 1 /)
    xyz(:,  1) = (/  1.395000_wp,  0.000000_wp,  0.000000_wp /)
    xyz(:,  2) = (/  0.697500_wp,  1.208105_wp,  0.000000_wp /)
    xyz(:,  3) = (/ -0.697500_wp,  1.208105_wp,  0.000000_wp /)
    xyz(:,  4) = (/ -1.395000_wp,  0.000000_wp,  0.000000_wp /)
    xyz(:,  5) = (/ -0.697500_wp, -1.208105_wp,  0.000000_wp /)
    xyz(:,  6) = (/  0.697500_wp, -1.208105_wp,  0.000000_wp /)
    xyz(:,  7) = (/  2.481000_wp,  0.000000_wp,  0.000000_wp /)
    xyz(:,  8) = (/  1.240500_wp,  2.148609_wp,  0.000000_wp /)
    xyz(:,  9) = (/ -1.240500_wp,  2.148609_wp,  0.000000_wp /)
    xyz(:, 10) = (/ -2.481000_wp,  0.000000_wp,  0.000000_wp /)
    xyz(:, 11) = (/ -1.240500_wp, -2.148609_wp,  0.000000_wp /)
    xyz(:, 12) = (/  1.240500_wp, -2.148609_wp,  0.000000_wp /)

case (13) ! Toluene (C6H5CH3)
    nsite = 15; resname = "TOL"; rho_exp = 0.862_wp; eps_exp = 2.38_wp
    allocate(ele(nsite), xyz(3, nsite))
    ele = (/ 6, 6, 6, 6, 6, 6, 6, 1, 1, 1, 1, 1, 1, 1, 1 /)
    xyz(:,  1) = (/  1.395000_wp,  0.000000_wp,  0.000000_wp /)
    xyz(:,  2) = (/  0.697500_wp,  1.208105_wp,  0.000000_wp /)
    xyz(:,  3) = (/ -0.697500_wp,  1.208105_wp,  0.000000_wp /)
    xyz(:,  4) = (/ -1.395000_wp,  0.000000_wp,  0.000000_wp /)
    xyz(:,  5) = (/ -0.697500_wp, -1.208105_wp,  0.000000_wp /)
    xyz(:,  6) = (/  0.697500_wp, -1.208105_wp,  0.000000_wp /)
    xyz(:,  7) = (/  2.903000_wp,  0.000000_wp,  0.000000_wp /)
    xyz(:,  8) = (/  1.240500_wp,  2.148609_wp,  0.000000_wp /)
    xyz(:,  9) = (/ -1.240500_wp,  2.148609_wp,  0.000000_wp /)
    xyz(:, 10) = (/ -2.481000_wp,  0.000000_wp,  0.000000_wp /)
    xyz(:, 11) = (/ -1.240500_wp, -2.148609_wp,  0.000000_wp /)
    xyz(:, 12) = (/  1.240500_wp, -2.148609_wp,  0.000000_wp /)
    xyz(:, 13) = (/  3.273579_wp,  0.000000_wp,  1.029324_wp /)
    xyz(:, 14) = (/  3.273579_wp, -0.891420_wp, -0.514662_wp /)
    xyz(:, 15) = (/  3.273579_wp,  0.891420_wp, -0.514662_wp /)

case default
    nsite = 0; resname = "SLV"; rho_exp = 0.90_wp; eps_exp = 20.0_wp
end select
end subroutine get_builtin_solvent_geom


!!---- Load a custom rigid solvent molecule from .xyz, .chg, .pqr, or .mol2
subroutine load_custom_solvent_file(fname, nsite, ele, xyz, has_q, q_file, has_conn, conn_mat, ierr)
implicit none
character(len=*), intent(in) :: fname
integer, intent(out) :: nsite, ierr
integer, allocatable, intent(out) :: ele(:)
real(wp), allocatable, intent(out) :: xyz(:,:), q_file(:)
logical, intent(out) :: has_q, has_conn
integer(2), allocatable, intent(out) :: conn_mat(:,:)

integer :: iu, ios, lfn, i, n, nb, id1, id2, bid, z_val, mode_ext, cnt
character(len=260) :: line
character(len=32) :: t1, t2, t4, t6
character(len=8) :: ext_low
real(wp) :: x_v, y_v, z_v, q_v
logical :: exists, in_atom, in_bond
integer, allocatable :: ele_tmp(:)
real(wp), allocatable :: xyz_tmp(:,:), q_tmp(:)

ierr = 0; nsite = 0; has_q = .false.; has_conn = .false.
inquire(file=trim(fname), exist=exists)
if (.not. exists) then; ierr = 20; return; end if

! Detect extension (1=xyz, 2=chg, 3=pqr, 4=mol2)
lfn = len_trim(fname)
ext_low = ""
if (lfn >= 5) then
    if (fname(lfn-4:lfn) == ".mol2" .or. fname(lfn-4:lfn) == ".MOL2") ext_low = ".mol2"
end if
if (len_trim(ext_low) == 0 .and. lfn >= 4) then
    ext_low = fname(lfn-3:lfn)
    do i = 1, 4
        if (iachar(ext_low(i:i)) >= iachar('A') .and. iachar(ext_low(i:i)) <= iachar('Z')) then
            ext_low(i:i) = achar(iachar(ext_low(i:i)) + 32)
        end if
    end do
end if

select case (trim(ext_low))
case (".xyz");  mode_ext = 1
case (".chg");  mode_ext = 2
case (".pqr");  mode_ext = 3
case (".mol2"); mode_ext = 4
case default;   ierr = 21; return
end select

open(newunit=iu, file=trim(fname), status="old", action="read", iostat=ios)
if (ios /= 0) then; ierr = 20; return; end if

if (mode_ext == 1) then
    ! .xyz format
    read(iu, *, iostat=ios) n
    if (ios /= 0 .or. n <= 0) then; close(iu); ierr = 22; return; end if
    read(iu, "(a)", iostat=ios) line
    allocate(ele(n), xyz(3, n), q_file(n), conn_mat(1, 1))
    q_file = 0.0_wp; conn_mat = 0_2
    do i = 1, n
        read(iu, *, iostat=ios) t1, x_v, y_v, z_v
        if (ios /= 0) then; close(iu); ierr = 22; return; end if
        z_val = md_sym_to_z(t1, .false.)
        if (z_val < 1 .or. z_val > 103) then; close(iu); ierr = 23; return; end if
        ele(i) = z_val; xyz(:, i) = (/ x_v, y_v, z_v /)
    end do
    nsite = n

else if (mode_ext == 2) then
    ! .chg format: sym x y z q
    has_q = .true.
    cnt = 0
    do
        read(iu, "(a)", iostat=ios) line
        if (ios /= 0) exit
        if (len_trim(line) == 0) cycle
        cnt = cnt + 1
    end do
    if (cnt <= 0) then; close(iu); ierr = 22; return; end if
    rewind(iu)
    allocate(ele(cnt), xyz(3, cnt), q_file(cnt), conn_mat(1, 1))
    conn_mat = 0_2; i = 0
    do
        read(iu, "(a)", iostat=ios) line
        if (ios /= 0) exit
        if (len_trim(line) == 0) cycle
        read(line, *, iostat=ios) t1, x_v, y_v, z_v, q_v
        if (ios /= 0) then; close(iu); ierr = 22; return; end if
        z_val = md_sym_to_z(t1, .false.)
        if (z_val < 1 .or. z_val > 103) then; close(iu); ierr = 23; return; end if
        i = i + 1
        ele(i) = z_val; xyz(:, i) = (/ x_v, y_v, z_v /); q_file(i) = q_v
    end do
    nsite = i

else if (mode_ext == 3) then
    ! .pqr format: ATOM/HETATM records
    has_q = .true.
    allocate(ele_tmp(512), xyz_tmp(3, 512), q_tmp(512))
    cnt = 0
    do
        read(iu, "(a)", iostat=ios) line
        if (ios /= 0) exit
        if (len_trim(line) < 55) cycle
        if (line(1:6) == "ATOM  " .or. line(1:6) == "HETATM") then
            cnt = cnt + 1
            if (cnt > size(ele_tmp)) then
                close(iu); deallocate(ele_tmp, xyz_tmp, q_tmp); ierr = 22; return
            end if
            read(line(31:54), *, iostat=ios) x_v, y_v, z_v
            if (ios /= 0) then
                close(iu); deallocate(ele_tmp, xyz_tmp, q_tmp); ierr = 22; return
            end if
            read(line(55:min(len_trim(line), 76)), *, iostat=ios) q_v
            if (ios /= 0) then
                close(iu); deallocate(ele_tmp, xyz_tmp, q_tmp); ierr = 22; return
            end if
            z_val = 0
            if (len_trim(line) >= 78) z_val = md_sym_to_z(line(77:78), .false.)
            if (z_val < 1) z_val = md_sym_to_z(line(13:16), .true.)
            if (z_val < 1 .or. z_val > 103) then
                close(iu); deallocate(ele_tmp, xyz_tmp, q_tmp); ierr = 23; return
            end if
            ele_tmp(cnt) = z_val
            xyz_tmp(:, cnt) = (/ x_v, y_v, z_v /)
            q_tmp(cnt) = q_v
        end if
    end do
    if (cnt <= 0) then
        close(iu); deallocate(ele_tmp, xyz_tmp, q_tmp); ierr = 22; return
    end if
    nsite = cnt
    allocate(ele(nsite), xyz(3, nsite), q_file(nsite), conn_mat(1, 1))
    ele = ele_tmp(1:nsite); xyz = xyz_tmp(:, 1:nsite); q_file = q_tmp(1:nsite)
    conn_mat = 0_2
    deallocate(ele_tmp, xyz_tmp, q_tmp)

else if (mode_ext == 4) then
    ! .mol2 format (@<TRIPOS>ATOM and optional @<TRIPOS>BOND)
    allocate(ele_tmp(512), xyz_tmp(3, 512), q_tmp(512))
    cnt = 0; nb = 0; in_atom = .false.; in_bond = .false.
    do
        read(iu, "(a)", iostat=ios) line
        if (ios /= 0) exit
        if (index(line, "@<TRIPOS>ATOM") > 0) then
            in_atom = .true.; in_bond = .false.; cycle
        else if (index(line, "@<TRIPOS>BOND") > 0) then
            in_atom = .false.; in_bond = .true.
            if (cnt > 0 .and. .not. allocated(conn_mat)) then
                allocate(conn_mat(cnt, cnt)); conn_mat = 0_2
            end if
            cycle
        else if (index(line, "@<TRIPOS>") > 0) then
            in_atom = .false.; in_bond = .false.; cycle
        end if
        if (len_trim(line) == 0) cycle
        if (in_atom) then
            read(line, *, iostat=ios) t1, t2, x_v, y_v, z_v, t6
            if (ios /= 0) cycle
            cnt = cnt + 1
            if (cnt > size(ele_tmp)) then
                close(iu); deallocate(ele_tmp, xyz_tmp, q_tmp); ierr = 22; return
            end if
            z_val = md_sym_to_z(t6, .false.)
            if (z_val < 1) z_val = md_sym_to_z(t2, .true.)
            if (z_val < 1 .or. z_val > 103) then
                close(iu); deallocate(ele_tmp, xyz_tmp, q_tmp); ierr = 23; return
            end if
            ele_tmp(cnt) = z_val
            xyz_tmp(:, cnt) = (/ x_v, y_v, z_v /)
            q_tmp(cnt) = 0.0_wp
        else if (in_bond .and. allocated(conn_mat)) then
            read(line, *, iostat=ios) bid, id1, id2, t4
            if (ios /= 0) cycle
            if (id1 >= 1 .and. id1 <= cnt .and. id2 >= 1 .and. id2 <= cnt .and. id1 /= id2) then
                nb = nb + 1
                select case (trim(adjustl(t4)))
                case ("1");          conn_mat(id1, id2) = 1_2
                case ("2");          conn_mat(id1, id2) = 2_2
                case ("3");          conn_mat(id1, id2) = 3_2
                case ("ar", "AR");   conn_mat(id1, id2) = 4_2
                case ("am", "AM");   conn_mat(id1, id2) = 1_2
                case default;        conn_mat(id1, id2) = 1_2
                end select
                conn_mat(id2, id1) = conn_mat(id1, id2)
            end if
        end if
    end do
    if (cnt <= 0) then
        close(iu); deallocate(ele_tmp, xyz_tmp, q_tmp); ierr = 22; return
    end if
    nsite = cnt
    allocate(ele(nsite), xyz(3, nsite), q_file(nsite))
    ele = ele_tmp(1:nsite); xyz = xyz_tmp(:, 1:nsite); q_file = 0.0_wp
    deallocate(ele_tmp, xyz_tmp, q_tmp)
    if (allocated(conn_mat) .and. nb > 0) then
        has_conn = .true.
    else
        if (allocated(conn_mat)) deallocate(conn_mat)
        allocate(conn_mat(1, 1)); conn_mat = 0_2
        has_conn = .false.
    end if
end if
close(iu)
end subroutine load_custom_solvent_file


!!---- Align rigid solvent coordinates into COM principal-inertia body frame
!!     and build solvent-solvent pairwise LJ/Coulomb lookup tables.
subroutine solvent_prepare_body_frame(slv, xyz_ang)
implicit none
type(solvent_model_t), intent(inout) :: slv
real(wp), intent(in) :: xyz_ang(3, slv%nsite)

integer :: ns, a, b, j, k, info_eig, elem_cnt(103)
real(wp) :: com(3), d(3), r2, Iten(3, 3), evals(3), work_eig(32), Q(3, 3), det_q
real(wp) :: rmin_ab, sig_ab, eps_ab, qij
character(len=2) :: sym
character(len=8) :: cidx

ns = slv%nsite
slv%mol_mass = sum(slv%site_mass)
slv%inv_mass = 1.0_wp / max(1.0D-12, slv%mol_mass)

com = 0.0_wp
do a = 1, ns
    com = com + slv%site_mass(a) * xyz_ang(:, a)
end do
com = com * slv%inv_mass

! Build lab-frame inertia tensor about COM
Iten = 0.0_wp
do a = 1, ns
    d = xyz_ang(:, a) - com
    r2 = d(1)*d(1) + d(2)*d(2) + d(3)*d(3)
    do j = 1, 3
        Iten(j, j) = Iten(j, j) + slv%site_mass(a) * r2
        do k = 1, 3
            Iten(k, j) = Iten(k, j) - slv%site_mass(a) * d(k) * d(j)
        end do
    end do
end do

Q = 0.0_wp; Q(1, 1) = 1.0_wp; Q(2, 2) = 1.0_wp; Q(3, 3) = 1.0_wp
slv%inertia = 0.0_wp; slv%inv_inertia = 0.0_wp

if (ns >= 2) then
    call dsyev('V', 'U', 3, Iten, 3, evals, work_eig, 32, info_eig)
    if (info_eig == 0) then
        ! Order descending: I1 >= I2 >= I3 >= 0 (linear axis automatically on body Z = col 3)
        slv%inertia(1) = max(0.0_wp, evals(3))
        slv%inertia(2) = max(0.0_wp, evals(2))
        slv%inertia(3) = max(0.0_wp, evals(1))
        Q(:, 1) = Iten(:, 3)
        Q(:, 2) = Iten(:, 2)
        Q(:, 3) = Iten(:, 1)
        det_q = dot_product(Q(:, 1), cross3(Q(:, 2), Q(:, 3)))
        if (det_q < 0.0_wp) Q(:, 3) = -Q(:, 3)
        call reorth_rot3(Q)
    end if
end if

if (ns == 1 .or. slv%inertia(1) < 1.0D-8) then
    slv%n_rot_dof = 0
    slv%inertia = 0.0_wp
    slv%inv_inertia = 0.0_wp
else if (slv%inertia(3) < 1.0D-6 * slv%inertia(1)) then
    slv%n_rot_dof = 2
    slv%inertia(3) = 0.0_wp
    slv%inv_inertia(1) = 1.0_wp / slv%inertia(1)
    slv%inv_inertia(2) = 1.0_wp / slv%inertia(2)
    slv%inv_inertia(3) = 0.0_wp
else
    slv%n_rot_dof = 3
    slv%inv_inertia(1) = 1.0_wp / slv%inertia(1)
    slv%inv_inertia(2) = 1.0_wp / slv%inertia(2)
    slv%inv_inertia(3) = 1.0_wp / slv%inertia(3)
end if
slv%n_dof = 3 + slv%n_rot_dof

slv%rmol = 0.0_wp
do a = 1, ns
    d = xyz_ang(:, a) - com
    slv%body_xyz(:, a) = matmul(transpose(Q), d)
    slv%rmol = max(slv%rmol, sqrt(dot_product(slv%body_xyz(:, a), slv%body_xyz(:, a))))
end do

! Generate clean 4-char PDB atom names
if (slv%isolv_id == 1 .and. ns == 3) then
    slv%pdb_aname(1) = " OW "
    slv%pdb_aname(2) = "HW1 "
    slv%pdb_aname(3) = "HW2 "
else
    elem_cnt = 0
    do a = 1, ns
        j = max(1, min(103, slv%eleidx(a)))
        elem_cnt(j) = elem_cnt(j) + 1
        sym = adjustl(md_elem_sym(j))
        write(cidx, "(i0)") elem_cnt(j)
        if (len_trim(sym) == 1) then
            if (len_trim(cidx) == 1) then
                slv%pdb_aname(a) = " " // trim(sym) // trim(cidx) // " "
            else
                slv%pdb_aname(a) = " " // trim(sym) // cidx(1:2)
            end if
        else
            if (len_trim(cidx) == 1) then
                slv%pdb_aname(a) = trim(sym) // trim(cidx) // " "
            else
                slv%pdb_aname(a) = trim(sym) // cidx(1:2)
            end if
        end if
    end do
end if

! Precompute solvent-solvent pairwise LJ & Coulomb lookup tables
if (allocated(slv%ss_eps4))   deallocate(slv%ss_eps4)
if (allocated(slv%ss_sig6))   deallocate(slv%ss_sig6)
if (allocated(slv%ss_qij))    deallocate(slv%ss_qij)
if (allocated(slv%ss_has_lj)) deallocate(slv%ss_has_lj)
if (allocated(slv%ss_has_q))  deallocate(slv%ss_has_q)
allocate(slv%ss_eps4(ns, ns), slv%ss_sig6(ns, ns), slv%ss_qij(ns, ns))
allocate(slv%ss_has_lj(ns, ns), slv%ss_has_q(ns, ns))

do b = 1, ns
    do a = 1, ns
        eps_ab = sqrt(max(0.0_wp, slv%vdw_eps(a) * slv%vdw_eps(b)))
        rmin_ab = slv%vdw_rstar(a) + slv%vdw_rstar(b)
        if (eps_ab > 1.0D-12 .and. rmin_ab > 1.0D-4) then
            sig_ab = rmin_ab / TWO_SIXTH_MD
            slv%ss_eps4(a, b) = 4.0_wp * eps_ab
            slv%ss_sig6(a, b) = (sig_ab * sig_ab * sig_ab) * (sig_ab * sig_ab * sig_ab)
            slv%ss_has_lj(a, b) = .true.
        else
            slv%ss_eps4(a, b) = 0.0_wp
            slv%ss_sig6(a, b) = 0.0_wp
            slv%ss_has_lj(a, b) = .false.
        end if
        qij = coul_gaff_ka * slv%q_site(a) * slv%q_site(b)
        slv%ss_qij(a, b) = qij
        slv%ss_has_q(a, b) = (abs(qij) > 1.0D-14)
    end do
end do
end subroutine solvent_prepare_body_frame


!!---- Build solute-solvent pairwise interaction tables (Lorentz-Berthelot)
subroutine solvent_build_pair_tables(sol, slv)
implicit none
type(solute_param_t), intent(in) :: sol
type(solvent_model_t), intent(inout) :: slv
integer :: is, a, nsol, ns
real(wp) :: eps_ab, rmin_ab, sig_ab, qij

nsol = sol%nsol; ns = slv%nsite
if (allocated(slv%sw_eps4))   deallocate(slv%sw_eps4)
if (allocated(slv%sw_sig6))   deallocate(slv%sw_sig6)
if (allocated(slv%sw_rmin))   deallocate(slv%sw_rmin)
if (allocated(slv%sw_qij))    deallocate(slv%sw_qij)
if (allocated(slv%sw_has_lj)) deallocate(slv%sw_has_lj)
if (allocated(slv%sw_has_q))  deallocate(slv%sw_has_q)

slv%pair_nsol = nsol
allocate(slv%sw_eps4(nsol, ns), slv%sw_sig6(nsol, ns), slv%sw_rmin(nsol, ns))
allocate(slv%sw_qij(nsol, ns), slv%sw_has_lj(nsol, ns), slv%sw_has_q(nsol, ns))

do a = 1, ns
    do is = 1, nsol
        rmin_ab = sol%vdw_rstar(is) + slv%vdw_rstar(a)
        slv%sw_rmin(is, a) = rmin_ab
        eps_ab = sqrt(max(0.0_wp, sol%vdw_eps(is) * slv%vdw_eps(a)))
        if (eps_ab > 1.0D-12 .and. rmin_ab > 1.0D-4) then
            sig_ab = rmin_ab / TWO_SIXTH_MD
            slv%sw_eps4(is, a) = 4.0_wp * eps_ab
            slv%sw_sig6(is, a) = (sig_ab * sig_ab * sig_ab) * (sig_ab * sig_ab * sig_ab)
            slv%sw_has_lj(is, a) = .true.
        else
            slv%sw_eps4(is, a) = 0.0_wp
            slv%sw_sig6(is, a) = 0.0_wp
            slv%sw_has_lj(is, a) = .false.
        end if
        qij = coul_gaff_ka * sol%q_atm(is) * slv%q_site(a)
        slv%sw_qij(is, a) = qij
        slv%sw_has_q(is, a) = (abs(qij) > 1.0D-14)
    end do
end do
end subroutine solvent_build_pair_tables


!!---- Build complete rigid solvent model (built-in 1..13 or custom file 14)
!!     ierr = 0: OK; 10: gaff2.dat missing; 20..23: custom file read error; 3: charges failed
subroutine solvent_build_model(ctrl, slv, ierr)
implicit none
type(solv_ctrl_t), intent(in) :: ctrl
type(solvent_model_t), intent(out) :: slv
integer, intent(out) :: ierr

integer, parameter :: MAXELE_PG = 150
type(gaff_param_db_t) :: db
type(uff_ptype_t) :: uff_tab(N_UFF_TYPES)
character(len=260) :: dat_path
character(len=3) :: resn
logical :: found_dat, has_q_file, has_conn_file, scf_ok, use_eeqbc
integer :: ns, i, k, tid, nbond, ierr_loc, conn_dim, chgnet_slv
real(wp) :: rho_exp, eps_exp, cell_zero(3, 3), rlam_e, v_vdw, v_pack
integer, allocatable :: ele(:)
real(wp), allocatable :: xyz_ang(:,:), xyz_bohr(:,:), q_file(:)
integer(2), allocatable :: conn_mat(:,:)
character(len=2), allocatable :: atypes(:)
integer, allocatable :: b_i(:), b_j(:), b_shift(:,:), bo_kek(:), fchg(:)
real(wp) :: e_chi(MAXELE_PG), e_eta(MAXELE_PG), e_rad(MAXELE_PG), e_kcn(MAXELE_PG)
real(wp) :: e_kqc(MAXELE_PG), e_kqe(MAXELE_PG), e_cap(MAXELE_PG), e_rcov(MAXELE_PG)
real(wp) :: e_acn(MAXELE_PG), e_en(MAXELE_PG)

call solvent_free(slv)
ierr = 0
slv%isolv_id = ctrl%isolv_id

if (ctrl%isolv_id == 1) then
    ! Exact OPC3 rigid water model
    call get_builtin_solvent_geom(1, ns, ele, xyz_ang, resn, rho_exp, eps_exp)
    slv%name      = builtin_solvent_name(1)
    slv%resname   = resn
    slv%chg_label = "OPC3"
    slv%nsite     = ns
    slv%rho_init  = rho_exp
    slv%eps_rf    = eps_exp
    slv%rcut_def  = 9.0_wp
    allocate(slv%eleidx(ns), slv%atype(ns), slv%lj_src(ns), slv%pdb_aname(ns))
    allocate(slv%body_xyz(3, ns), slv%site_mass(ns), slv%q_site(ns), slv%vdw_rstar(ns), slv%vdw_eps(ns))
    slv%eleidx    = ele
    slv%atype     = (/ "ow", "hw", "hw" /)
    slv%lj_src    = (/ "OPC3 ", "OPC3 ", "OPC3 " /)
    slv%site_mass = (/ OPC3_MO, OPC3_MH, OPC3_MH /)
    slv%q_site    = (/ OPC3_QO, OPC3_QH, OPC3_QH /)
    slv%vdw_rstar = (/ OPC3_RSTAR_O, 0.0_wp, 0.0_wp /)
    slv%vdw_eps   = (/ OPC3_EPS_O,   0.0_wp, 0.0_wp /)
    call solvent_prepare_body_frame(slv, xyz_ang)
    deallocate(ele, xyz_ang)
    return
end if

! Non-aqueous solvent (built-in 2..13 or custom file 14)
has_q_file = .false.; has_conn_file = .false.
if (ctrl%isolv_id >= 2 .and. ctrl%isolv_id <= N_BUILTIN_SOLVENTS) then
    call get_builtin_solvent_geom(ctrl%isolv_id, ns, ele, xyz_ang, resn, rho_exp, eps_exp)
    slv%name     = builtin_solvent_name(ctrl%isolv_id)
    slv%resname  = resn
    slv%rho_init = rho_exp
    slv%eps_rf   = eps_exp
    slv%rcut_def = 10.0_wp
    allocate(q_file(ns), conn_mat(1, 1))
    q_file = 0.0_wp; conn_mat = 0_2
else
    call load_custom_solvent_file(ctrl%custom_slv_file, ns, ele, xyz_ang, has_q_file, q_file, &
                                  has_conn_file, conn_mat, ierr_loc)
    if (ierr_loc /= 0) then; ierr = ierr_loc; return; end if
    slv%name     = "Custom (" // trim(ctrl%custom_slv_file) // ")"
    slv%resname  = "SLV"
    slv%src_file = trim(ctrl%custom_slv_file)
    slv%eps_rf   = ctrl%custom_slv_eps_rf
    slv%rcut_def = 10.0_wp
    rho_exp      = 0.90_wp
end if

! Load GAFF2 + UFF LJ parameters
call gaff_find_dat_file(2, dat_path, found_dat)
if (.not. found_dat) then
    deallocate(ele, xyz_ang, q_file, conn_mat); ierr = 10; return
end if
call gaff_load_dat(trim(dat_path), db, ierr_loc)
if (ierr_loc /= 0) then
    deallocate(ele, xyz_ang, q_file, conn_mat); ierr = 10; return
end if
call uff_load_table(uff_tab)

allocate(xyz_bohr(3, ns), atypes(ns))
xyz_bohr = xyz_ang / b2a_ff
cell_zero = 0.0_wp
conn_dim = size(conn_mat, 1)
chgnet_slv = 0
if (has_q_file) chgnet_slv = nint(sum(q_file))

call gaff_assign_atom_types_core(2, ns, ele, xyz_bohr, 0, cell_zero, &
                                 has_conn_file, conn_dim, conn_mat, chgnet_slv, atypes, ierr_loc, &
                                 nbond_out=nbond, b_i_out=b_i, b_j_out=b_j, &
                                 b_shift_out=b_shift, bo_kek_out=bo_kek, fchg_out=fchg)
if (ierr_loc == 2) then
    call gaff_free_db(db); deallocate(ele, xyz_ang, xyz_bohr, q_file, conn_mat, atypes)
    ierr = 2; return
else if (ierr_loc /= 0) then
    atypes = "DU"; nbond = 0
    if (allocated(b_i))     deallocate(b_i)
    if (allocated(b_j))     deallocate(b_j)
    if (allocated(b_shift)) deallocate(b_shift)
    if (allocated(bo_kek))  deallocate(bo_kek)
    if (allocated(fchg))    deallocate(fchg)
    allocate(b_i(1), b_j(1), b_shift(3, 1), bo_kek(1), fchg(ns))
    b_i = 0; b_j = 0; b_shift = 0; bo_kek = 1; fchg = 0
end if

slv%nsite = ns
allocate(slv%eleidx(ns), slv%atype(ns), slv%lj_src(ns), slv%pdb_aname(ns))
allocate(slv%body_xyz(3, ns), slv%site_mass(ns), slv%q_site(ns), slv%vdw_rstar(ns), slv%vdw_eps(ns))
slv%eleidx = ele
slv%n_gaff2 = 0; slv%n_uff = 0

do i = 1, ns
    slv%site_mass(i) = elem_mass_amu(ele(i))
    tid = gaff_type_id(db, atypes(i))
    if (tid > 0) then
        if (db%has_vdw(tid)) then
            slv%atype(i) = atypes(i)
            slv%lj_src(i) = "GAFF2"
            slv%vdw_rstar(i) = db%vdw_rstar(tid)
            slv%vdw_eps(i) = db%vdw_eps(tid)
            slv%n_gaff2 = slv%n_gaff2 + 1
            cycle
        end if
    end if
    slv%atype(i) = md_elem_sym(ele(i))
    slv%lj_src(i) = "UFF  "
    slv%vdw_rstar(i) = 1.9_wp
    slv%vdw_eps(i) = 0.05_wp
    do k = 1, N_UFF_TYPES
        if (uff_tab(k)%z == ele(i)) then
            slv%vdw_rstar(i) = 0.5_wp * uff_tab(k)%x1
            slv%vdw_eps(i) = uff_tab(k)%D1
            exit
        end if
    end do
    slv%n_uff = slv%n_uff + 1
end do
call gaff_free_db(db)

! Solvent atomic charges: file charges for .chg/.pqr; else ABCG2 -> EEQBC fallback
slv%q_site = 0.0_wp
use_eeqbc = .false.
if (has_q_file) then
    slv%q_site = q_file
    slv%chg_label = "Loaded from solvent file (.chg/.pqr)"
else if (ns == 1) then
    slv%q_site(1) = real(chgnet_slv, wp)
    slv%chg_label = "Monoatomic"
else if (slv%n_uff == 0) then
    call gaff_compute_bcc_charges(2, ns, ele, xyz_bohr, 0, cell_zero, &
                                  nbond, b_i, b_j, b_shift, bo_kek, fchg, &
                                  chgnet_slv, slv%q_site, scf_ok, ierr_loc)
    if (ierr_loc == 0 .and. scf_ok) then
        slv%chg_label = "ABCG2 (auto)"
    else
        use_eeqbc = .true.
        slv%chg_label = "EEQBC (auto fallback)"
    end if
else
    use_eeqbc = .true.
    slv%chg_label = "EEQBC (auto fallback)"
end if

if (use_eeqbc) then
    call genEEQBCparm(e_chi, e_eta, e_rad, e_kcn, e_kqc, e_kqe, e_cap, e_rcov, e_acn, e_en)
    call calcEEQBC_core(ns, ele, xyz_bohr, MAXELE_PG, e_chi, e_eta, e_rad, &
                        e_kcn, e_kqc, e_kqe, e_cap, e_rcov, e_acn, e_en, &
                        real(chgnet_slv, wp), 0, cell_zero, max(1, ctrl%nthr), &
                        slv%q_site, rlam_e, ierr_loc)
    if (ierr_loc /= 0) then
        ierr = 3
        deallocate(ele, xyz_ang, xyz_bohr, q_file, conn_mat, atypes, b_i, b_j, b_shift, bo_kek, fchg)
        call solvent_free(slv); return
    end if
end if

! Estimate initial liquid packing density for custom solvent from molecular mass & vdW volume
if (ctrl%isolv_id > N_BUILTIN_SOLVENTS) then
    v_vdw = 0.0_wp
    do i = 1, ns
        v_vdw = v_vdw + (4.0_wp * pi_ff / 3.0_wp) * (0.82_wp * slv%vdw_rstar(i)) ** 3
    end do
    ! Approximate liquid molar volume (accounting for covalent overlap + liquid packing ~0.55)
    v_pack = max(25.0_wp, 1.35_wp * v_vdw)
    slv%rho_init = max(0.65_wp, min(2.20_wp, sum(slv%site_mass) / (DENS_NA_CONV * v_pack)))
end if

call solvent_prepare_body_frame(slv, xyz_ang)
deallocate(ele, xyz_ang, xyz_bohr, q_file, conn_mat, atypes, b_i, b_j, b_shift, bo_kek, fchg)
end subroutine solvent_build_model


!!==============================================================================
!! Section 4: Symplectic Rigid-Body Propagator (DLM), Box Packing & NPT MD Engine
!!==============================================================================

!!---- Exact elementary free-rotor rotation about principal body axis ax (1, 2, or 3)
!!     Preserves lab angular momentum L_lab = R * pi_b and det(R) = +1 identically.
pure subroutine dlm_axis_rot(ax, dt_sub, inv_I, R, pi_b)
implicit none
integer, intent(in) :: ax
real(wp), intent(in) :: dt_sub, inv_I
real(wp), intent(inout) :: R(3, 3), pi_b(3)
real(wp) :: th, c, s, col_j(3), col_k(3), pj, pk
integer :: j, k

if (inv_I <= 0.0_wp) return
th = (pi_b(ax) * inv_I) * dt_sub
if (abs(th) < 1.0D-15) return
c = cos(th); s = sin(th)

if (ax == 1) then;      j = 2; k = 3
else if (ax == 2) then; j = 3; k = 1
else;                   j = 1; k = 2
end if

col_j =  c * R(:, j) + s * R(:, k)
col_k = -s * R(:, j) + c * R(:, k)
R(:, j) = col_j
R(:, k) = col_k

pj =  c * pi_b(j) + s * pi_b(k)
pk = -s * pi_b(j) + c * pi_b(k)
pi_b(j) = pj
pi_b(k) = pk
end subroutine dlm_axis_rot


!!---- Symmetric 2nd-order Dullweber-Leimkuhler-McLachlan free-rotor propagation
!!     Handles nonlinear (3 DOF), linear (2 DOF), and monoatomic (0 DOF) rigid bodies.
pure subroutine rigid_free_rot_step(slv, R, pi_b, h)
implicit none
type(solvent_model_t), intent(in) :: slv
real(wp), intent(inout) :: R(3, 3), pi_b(3)
real(wp), intent(in) :: h
real(wp) :: w_b(3), dR(3, 3)

if (slv%n_rot_dof == 0) then
    return
else if (slv%n_rot_dof == 2) then
    ! Linear rotor along body Z: I1 == I2, pi_b(3) == 0 -> constant body omega
    pi_b(3) = 0.0_wp
    w_b(1) = (pi_b(1) * slv%inv_inertia(1)) * h
    w_b(2) = (pi_b(2) * slv%inv_inertia(2)) * h
    w_b(3) = 0.0_wp
    call rodrigues_mat(w_b, dR)
    R = matmul(R, dR)
else
    call dlm_axis_rot(3, 0.5_wp * h, slv%inv_inertia(3), R, pi_b)
    call dlm_axis_rot(2, 0.5_wp * h, slv%inv_inertia(2), R, pi_b)
    call dlm_axis_rot(1,        h,   slv%inv_inertia(1), R, pi_b)
    call dlm_axis_rot(2, 0.5_wp * h, slv%inv_inertia(2), R, pi_b)
    call dlm_axis_rot(3, 0.5_wp * h, slv%inv_inertia(3), R, pi_b)
end if
end subroutine rigid_free_rot_step


!!---- Compute Cartesian site coordinates and COM-relative vectors for all solvent molecules
subroutine rigid_update_sites(slv, nslv, com_s, rot_s, u_site, r_site)
implicit none
type(solvent_model_t), intent(in) :: slv
integer, intent(in) :: nslv
real(wp), intent(in) :: com_s(3, nslv), rot_s(3, 3, nslv)
real(wp), intent(out) :: u_site(3, slv%nsite, nslv), r_site(3, slv%nsite, nslv)
integer :: iw, a, ns
ns = slv%nsite
do iw = 1, nslv
    do a = 1, ns
        u_site(:, a, iw) = matmul(rot_s(:, :, iw), slv%body_xyz(:, a))
        r_site(:, a, iw) = com_s(:, iw) + u_site(:, a, iw)
    end do
end do
end subroutine rigid_update_sites


!!---- Wrap molecule COMs into central periodic cell [-L/2, L/2)
subroutine wrap_coms_pbc(nslv, com_s, boxL)
implicit none
integer, intent(in) :: nslv
real(wp), intent(inout) :: com_s(3, nslv)
real(wp), intent(in) :: boxL(3)
real(wp) :: invL(3)
integer :: iw
invL = 1.0_wp / boxL
do iw = 1, nslv
    com_s(:, iw) = com_s(:, iw) - boxL * anint(com_s(:, iw) * invL)
end do
end subroutine wrap_coms_pbc


!!---- Pack rigid solvent molecules around frozen solute on an orthogonal periodic grid
subroutine pack_solvent_box(sol, slv, ctrl, rng, boxL, nslv, com_s, rot_s, ierr)
implicit none
type(solute_param_t), intent(in) :: sol
type(solvent_model_t), intent(in) :: slv
type(solv_ctrl_t), intent(in) :: ctrl
type(rng_state_t), intent(inout) :: rng
real(wp), intent(out) :: boxL(3)
integer, intent(out) :: nslv, ierr
real(wp), allocatable, intent(out) :: com_s(:,:), rot_s(:,:,:)

real(wp) :: lmin_req, v_mol, a_lat, dx_l, dy_l, dz_l, invL(3), p_c(3), R_try(3, 3)
real(wp) :: x_site(3), d(3), r2, rcut_clash, jitter
integer :: nx, ny, nz, ix, iy, iz, is, a, itry, ncand, cnt, ns
logical :: ok_orient
real(wp), allocatable :: tmp_com(:,:), tmp_rot(:,:,:)

ierr = 0; nslv = 0
ns = slv%nsite

! Enforce strict minimum-image safety with compression headroom for MC barostat
if (slv%isolv_id == 1) then
    lmin_req = max(22.5_wp, 2.0_wp * (ctrl%rcut_ang + 2.0_wp * slv%rmol + ctrl%rskin_ang) + 0.5_wp)
else
    lmin_req = max(22.5_wp, 1.05_wp * (2.0_wp * (ctrl%rcut_ang + 2.0_wp * slv%rmol + ctrl%rskin_ang) + 0.5_wp))
end if
do a = 1, 3
    boxL(a) = max(sol%span_box(a) + 2.0_wp * ctrl%pad_ang, lmin_req)
end do
invL = 1.0_wp / boxL

! Lattice spacing from target liquid molar volume (use ceiling so box never under-packs)
v_mol = slv%mol_mass / (DENS_NA_CONV * max(0.3_wp, slv%rho_init))
if (slv%isolv_id == 1) then
    a_lat = 1.01_wp * (v_mol ** (1.0_wp / 3.0_wp))
else
    a_lat = 1.03_wp * (v_mol ** (1.0_wp / 3.0_wp))
end if

nx = max(2, ceiling(boxL(1) / a_lat))
ny = max(2, ceiling(boxL(2) / a_lat))
nz = max(2, ceiling(boxL(3) / a_lat))
dx_l = boxL(1) / real(nx, wp)
dy_l = boxL(2) / real(ny, wp)
dz_l = boxL(3) / real(nz, wp)
jitter = min(0.25_wp, 0.08_wp * min(dx_l, dy_l, dz_l))

ncand = nx * ny * nz
allocate(tmp_com(3, ncand), tmp_rot(3, 3, ncand))
cnt = 0

do iz = 0, nz - 1
    do iy = 0, ny - 1
        do ix = 0, nx - 1
            p_c(1) = -0.5_wp * boxL(1) + (real(ix, wp) + 0.5_wp) * dx_l + (rng_u01(rng) - 0.5_wp) * jitter
            p_c(2) = -0.5_wp * boxL(2) + (real(iy, wp) + 0.5_wp) * dy_l + (rng_u01(rng) - 0.5_wp) * jitter
            p_c(3) = -0.5_wp * boxL(3) + (real(iz, wp) + 0.5_wp) * dz_l + (rng_u01(rng) - 0.5_wp) * jitter

            ! Quick COM rejection if inside solute core
            ok_orient = .false.
            do itry = 1, 12
                call random_rot_mat(rng, R_try)
                ok_orient = .true.
                outer_chk: do a = 1, ns
                    x_site = p_c + matmul(R_try, slv%body_xyz(:, a))
                    do is = 1, sol%nsol
                        d = x_site - sol%xyz_box(:, is)
                        d = d - boxL * anint(d * invL)
                        r2 = d(1)*d(1) + d(2)*d(2) + d(3)*d(3)
                        rcut_clash = max(1.85_wp, 0.78_wp * slv%sw_rmin(is, a))
                        if (r2 < rcut_clash * rcut_clash) then
                            ok_orient = .false.
                            exit outer_chk
                        end if
                    end do
                end do outer_chk
                if (ok_orient) exit
            end do
            if (.not. ok_orient) cycle

            cnt = cnt + 1
            tmp_com(:, cnt) = p_c
            tmp_rot(:, :, cnt) = R_try
        end do
    end do
end do

if (cnt <= 0) then
    deallocate(tmp_com, tmp_rot); ierr = 4; return
end if

nslv = cnt
allocate(com_s(3, nslv), rot_s(3, 3, nslv))
com_s = tmp_com(:, 1:nslv)
rot_s = tmp_rot(:, :, 1:nslv)
deallocate(tmp_com, tmp_rot)
end subroutine pack_solvent_box


!!---- Precompute exact multi-site analytical isotropic LJ dispersion tail constant
!!     C_tail (kcal/mol * A^3) so U_tail(V) = C_tail / V matches DispCorr = EnerPres.
pure real(wp) function calc_lj_tail_coeff(sol, slv, nslv, rcut) result(c_tail)
implicit none
type(solute_param_t), intent(in) :: sol
type(solvent_model_t), intent(in) :: slv
integer, intent(in) :: nslv
real(wp), intent(in) :: rcut
real(wp) :: rc3, rc9, ns_r, sum_vv, sum_sv, s6, eps_ab
integer :: a, b, is

rc3 = rcut * rcut * rcut
rc9 = rc3 * rc3 * rc3
ns_r = real(nslv, wp)

! Solvent-solvent multi-site tail: (8*pi/3) * N_s^2 * sum_{a,b} eps_ab * sig^6 * (sig^6/(3*rc^9) - 1/rc^3)
sum_vv = 0.0_wp
do b = 1, slv%nsite
    do a = 1, slv%nsite
        if (slv%ss_has_lj(a, b)) then
            eps_ab = 0.25_wp * slv%ss_eps4(a, b)
            s6 = slv%ss_sig6(a, b)
            sum_vv = sum_vv + eps_ab * s6 * (s6 / (3.0_wp * rc9) - 1.0_wp / rc3)
        end if
    end do
end do
c_tail = (8.0_wp * pi_ff / 3.0_wp) * ns_r * ns_r * sum_vv

! Solute-solvent multi-site tail: (16*pi/3) * N_s * sum_{is,a} eps * sig^6 * (...)
sum_sv = 0.0_wp
do a = 1, slv%nsite
    do is = 1, sol%nsol
        if (slv%sw_has_lj(is, a)) then
            eps_ab = 0.25_wp * slv%sw_eps4(is, a)
            s6 = slv%sw_sig6(is, a)
            sum_sv = sum_sv + eps_ab * s6 * (s6 / (3.0_wp * rc9) - 1.0_wp / rc3)
        end if
    end do
end do
c_tail = c_tail + (16.0_wp * pi_ff / 3.0_wp) * ns_r * sum_sv
end function calc_lj_tail_coeff


!!---- Build molecule-COM Verlet neighbor lists (solvent-solvent half-list + solute-solvent list)
subroutine nblist_build(sol, slv, nslv, com_s, boxL, rcut, rskin, nthr, nb)
implicit none
type(solute_param_t), intent(in) :: sol
type(solvent_model_t), intent(in) :: slv
integer, intent(in) :: nslv, nthr
real(wp), intent(in) :: com_s(3, nslv), boxL(3), rcut, rskin
type(md_nblist_t), intent(inout) :: nb

real(wp) :: invL(3), rlist_vv, rlist_vv2, rlist_sv, rlist_sv2, d(3), r2, ci(3), half_minL
integer :: iw, jw, is, tot_vv, tot_sv, pos
integer, allocatable :: cnt_vv(:), cnt_sv(:)

half_minL = 0.495_wp * minval(boxL)
rlist_vv = min(rcut + 2.0_wp * slv%rmol + rskin, half_minL)
rlist_sv = min(rcut + slv%rmol + rskin, half_minL)
rlist_vv2 = rlist_vv * rlist_vv
rlist_sv2 = rlist_sv * rlist_sv
invL = 1.0_wp / boxL

if (nb%nslv /= nslv) then
    call nblist_free(nb)
    nb%nslv = nslv
    allocate(nb%vv_off(nslv + 1), nb%sv_off(nslv + 1), nb%com_ref(3, nslv))
end if

allocate(cnt_vv(nslv), cnt_sv(nslv))
cnt_vv = 0; cnt_sv = 0

!$OMP parallel do default(none) shared(nslv, sol, com_s, boxL, invL, rlist_vv2, rlist_sv2, cnt_vv, cnt_sv) &
!$OMP private(iw, jw, is, ci, d, r2) schedule(dynamic, 16) num_threads(nthr)
do iw = 1, nslv
    ci = com_s(:, iw)
    do jw = iw + 1, nslv
        d = com_s(:, jw) - ci
        d = d - boxL * anint(d * invL)
        r2 = d(1)*d(1) + d(2)*d(2) + d(3)*d(3)
        if (r2 < rlist_vv2) cnt_vv(iw) = cnt_vv(iw) + 1
    end do
    do is = 1, sol%nsol
        d = ci - sol%xyz_box(:, is)
        d = d - boxL * anint(d * invL)
        r2 = d(1)*d(1) + d(2)*d(2) + d(3)*d(3)
        if (r2 < rlist_sv2) cnt_sv(iw) = cnt_sv(iw) + 1
    end do
end do
!$OMP end parallel do

nb%vv_off(1) = 1; nb%sv_off(1) = 1
do iw = 1, nslv
    nb%vv_off(iw + 1) = nb%vv_off(iw) + cnt_vv(iw)
    nb%sv_off(iw + 1) = nb%sv_off(iw) + cnt_sv(iw)
end do
tot_vv = nb%vv_off(nslv + 1) - 1
tot_sv = nb%sv_off(nslv + 1) - 1
nb%n_vv = tot_vv; nb%n_sv = tot_sv

if (tot_vv > nb%cap_vv) then
    if (allocated(nb%vv_nbr)) deallocate(nb%vv_nbr)
    nb%cap_vv = max(tot_vv + tot_vv / 4 + 64, 256)
    allocate(nb%vv_nbr(nb%cap_vv))
end if
if (tot_sv > nb%cap_sv) then
    if (allocated(nb%sv_nbr)) deallocate(nb%sv_nbr)
    nb%cap_sv = max(tot_sv + tot_sv / 4 + 64, 256)
    allocate(nb%sv_nbr(nb%cap_sv))
end if

!$OMP parallel do default(none) shared(nslv, sol, com_s, boxL, invL, rlist_vv2, rlist_sv2, nb) &
!$OMP private(iw, jw, is, ci, d, r2, pos) schedule(dynamic, 16) num_threads(nthr)
do iw = 1, nslv
    ci = com_s(:, iw)
    pos = nb%vv_off(iw)
    do jw = iw + 1, nslv
        d = com_s(:, jw) - ci
        d = d - boxL * anint(d * invL)
        r2 = d(1)*d(1) + d(2)*d(2) + d(3)*d(3)
        if (r2 < rlist_vv2) then
            nb%vv_nbr(pos) = jw
            pos = pos + 1
        end if
    end do
    pos = nb%sv_off(iw)
    do is = 1, sol%nsol
        d = ci - sol%xyz_box(:, is)
        d = d - boxL * anint(d * invL)
        r2 = d(1)*d(1) + d(2)*d(2) + d(3)*d(3)
        if (r2 < rlist_sv2) then
            nb%sv_nbr(pos) = is
            pos = pos + 1
        end if
    end do
end do
!$OMP end parallel do

nb%com_ref = com_s
nb%boxL_ref = boxL
deallocate(cnt_vv, cnt_sv)
end subroutine nblist_build


logical function nblist_needs_rebuild(nslv, com_s, boxL, rskin, nb) result(need)
implicit none
integer, intent(in) :: nslv
real(wp), intent(in) :: com_s(3, nslv), boxL(3), rskin
type(md_nblist_t), intent(in) :: nb
real(wp) :: max_d2, thresh2, d(3), d2, scale_err
integer :: iw

if (nb%nslv /= nslv) then; need = .true.; return; end if
scale_err = maxval(abs(boxL - nb%boxL_ref))
if (scale_err > 0.25_wp * rskin) then; need = .true.; return; end if
thresh2 = (0.48_wp * rskin) ** 2
max_d2 = 0.0_wp
do iw = 1, nslv
    d = com_s(:, iw) - nb%com_ref(:, iw)
    d2 = d(1)*d(1) + d(2)*d(2) + d(3)*d(3)
    if (d2 > max_d2) max_d2 = d2
end do
need = (max_d2 > thresh2)
end function nblist_needs_rebuild


!!---- Evaluate periodic MD potential energy, COM forces & lab-frame torques
!!     Uses finite-dielectric Reaction Field + multi-site LJ 12-6 + analytical
!!     isotropic dispersion tail U_tail = c_tail / V. Optional soft-core delta2
!!     smoothly untangles initial steric clashes during Stage-1 box relaxation.
subroutine eval_md_forces(sol, slv, nslv, com_s, u_site, r_site, boxL, rcut, c_tail, nb, nthr, &
                          e_pot, f_com, tau_lab, calc_forces, has_overlap, soft_delta2_opt)
implicit none
type(solute_param_t), intent(in) :: sol
type(solvent_model_t), intent(in) :: slv
integer, intent(in) :: nslv, nthr
real(wp), intent(in) :: com_s(3, nslv), u_site(3, slv%nsite, nslv), r_site(3, slv%nsite, nslv)
real(wp), intent(in) :: boxL(3), rcut, c_tail
type(md_nblist_t), intent(in) :: nb
logical, intent(in) :: calc_forces
real(wp), intent(out) :: e_pot, f_com(3, nslv), tau_lab(3, nslv)
logical, intent(out) :: has_overlap
real(wp), intent(in), optional :: soft_delta2_opt

real(wp), parameter :: R2_MIN_GUARD = 0.04_wp
real(wp) :: invL(3), rc2, k_rf, c_rf, g_rf_c, e_vv, e_sv, e_tail, vol, delta2
real(wp) :: sh(3), d(3), r2, r2_eff, inv_r2, inv_r, sr6, sr12, fac, fvec(3), r_s(3)
real(wp) :: eps4, s6, qij, fi_a(3), f_m_i(3), t_m_i(3), f_m_j(3), t_m_j(3)
integer :: iw, jw, k, is, a, b, ns, ovlp_cnt
logical :: use_soft
real(wp), allocatable :: f_loc(:,:), t_loc(:,:), x_j(:,:), fj_b(:,:)

ns = slv%nsite
invL = 1.0_wp / boxL
rc2 = rcut * rcut
call rf_constants(rcut, slv%eps_rf, k_rf, c_rf, g_rf_c)

delta2 = 0.0_wp; use_soft = .false.
if (present(soft_delta2_opt)) then
    if (soft_delta2_opt > 0.0_wp) then
        delta2 = soft_delta2_opt; use_soft = .true.
    end if
end if

e_vv = 0.0_wp; e_sv = 0.0_wp; ovlp_cnt = 0
if (calc_forces) then
    f_com = 0.0_wp; tau_lab = 0.0_wp
end if

!$OMP parallel default(none) &
!$OMP shared(sol, slv, nslv, ns, com_s, u_site, r_site, boxL, invL, rc2, k_rf, c_rf, nb, calc_forces, &
!$OMP        f_com, tau_lab, delta2, use_soft) &
!$OMP private(iw, jw, k, is, a, b, sh, d, r2, r2_eff, inv_r2, inv_r, sr6, sr12, fac, fvec, r_s, &
!$OMP         eps4, s6, qij, fi_a, f_m_i, t_m_i, f_m_j, t_m_j, f_loc, t_loc, x_j, fj_b) &
!$OMP reduction(+:e_vv, e_sv, ovlp_cnt) num_threads(nthr)

allocate(x_j(3, ns))
if (calc_forces) then
    allocate(f_loc(3, nslv), t_loc(3, nslv), fj_b(3, ns))
    f_loc = 0.0_wp; t_loc = 0.0_wp
end if

!$OMP do schedule(dynamic, 8)
do iw = 1, nslv
    ! 1. Solvent-solvent pairs (iw < jw)
    do k = nb%vv_off(iw), nb%vv_off(iw + 1) - 1
        jw = nb%vv_nbr(k)
        sh = -boxL * anint((com_s(:, jw) - com_s(:, iw)) * invL)
        do b = 1, ns
            x_j(:, b) = r_site(:, b, jw) + sh
        end do

        if (calc_forces) then
            f_m_i = 0.0_wp; t_m_i = 0.0_wp
            fj_b = 0.0_wp
        end if

        do a = 1, ns
            fi_a = 0.0_wp
            do b = 1, ns
                if ((.not. slv%ss_has_lj(a, b)) .and. (.not. slv%ss_has_q(a, b))) cycle
                d = x_j(:, b) - r_site(:, a, iw)
                r2 = d(1)*d(1) + d(2)*d(2) + d(3)*d(3)
                if (r2 >= rc2) cycle
                if (.not. use_soft .and. r2 < R2_MIN_GUARD) then
                    ovlp_cnt = ovlp_cnt + 1
                    r2_eff = R2_MIN_GUARD
                else
                    r2_eff = r2 + delta2
                end if
                inv_r2 = 1.0_wp / r2_eff
                fac = 0.0_wp
                if (slv%ss_has_lj(a, b)) then
                    eps4 = slv%ss_eps4(a, b)
                    s6   = slv%ss_sig6(a, b)
                    sr6  = s6 * inv_r2 * inv_r2 * inv_r2
                    sr12 = sr6 * sr6
                    e_vv = e_vv + eps4 * (sr12 - sr6)
                    if (calc_forces) fac = fac + eps4 * (12.0_wp * sr12 - 6.0_wp * sr6) * inv_r2
                end if
                if (slv%ss_has_q(a, b)) then
                    inv_r = sqrt(inv_r2)
                    qij   = slv%ss_qij(a, b)
                    e_vv  = e_vv + qij * (inv_r + k_rf * r2 - c_rf)
                    if (calc_forces) fac = fac + qij * (inv_r * inv_r2 - 2.0_wp * k_rf)
                end if
                if (calc_forces) then
                    fvec = fac * d
                    fi_a = fi_a - fvec
                    fj_b(:, b) = fj_b(:, b) + fvec
                end if
            end do
            if (calc_forces) then
                f_m_i = f_m_i + fi_a
                t_m_i = t_m_i + cross3(u_site(:, a, iw), fi_a)
            end if
        end do

        if (calc_forces) then
            f_m_j = 0.0_wp; t_m_j = 0.0_wp
            do b = 1, ns
                f_m_j = f_m_j + fj_b(:, b)
                t_m_j = t_m_j + cross3(u_site(:, b, jw), fj_b(:, b))
            end do
            f_loc(:, iw) = f_loc(:, iw) + f_m_i
            t_loc(:, iw) = t_loc(:, iw) + t_m_i
            f_loc(:, jw) = f_loc(:, jw) + f_m_j
            t_loc(:, jw) = t_loc(:, jw) + t_m_j
        end if
    end do

    ! 2. Frozen solute - solvent pairs
    do k = nb%sv_off(iw), nb%sv_off(iw + 1) - 1
        is = nb%sv_nbr(k)
        r_s = sol%xyz_box(:, is)
        sh = -boxL * anint((com_s(:, iw) - r_s) * invL)

        do a = 1, ns
            if ((.not. slv%sw_has_lj(is, a)) .and. (.not. slv%sw_has_q(is, a))) cycle
            d = (r_site(:, a, iw) + sh) - r_s
            r2 = d(1)*d(1) + d(2)*d(2) + d(3)*d(3)
            if (r2 >= rc2) cycle
            if (.not. use_soft .and. r2 < R2_MIN_GUARD) then
                ovlp_cnt = ovlp_cnt + 1
                r2_eff = R2_MIN_GUARD
            else
                r2_eff = r2 + delta2
            end if
            inv_r2 = 1.0_wp / r2_eff
            fac = 0.0_wp
            if (slv%sw_has_lj(is, a)) then
                eps4 = slv%sw_eps4(is, a)
                s6   = slv%sw_sig6(is, a)
                sr6  = s6 * inv_r2 * inv_r2 * inv_r2
                sr12 = sr6 * sr6
                e_sv = e_sv + eps4 * (sr12 - sr6)
                if (calc_forces) fac = fac + eps4 * (12.0_wp * sr12 - 6.0_wp * sr6) * inv_r2
            end if
            if (slv%sw_has_q(is, a)) then
                inv_r = sqrt(inv_r2)
                qij   = slv%sw_qij(is, a)
                e_sv  = e_sv + qij * (inv_r + k_rf * r2 - c_rf)
                if (calc_forces) fac = fac + qij * (inv_r * inv_r2 - 2.0_wp * k_rf)
            end if
            if (calc_forces) then
                fvec = fac * d
                f_loc(:, iw) = f_loc(:, iw) + fvec
                t_loc(:, iw) = t_loc(:, iw) + cross3(u_site(:, a, iw), fvec)
            end if
        end do
    end do
end do
!$OMP end do

if (calc_forces) then
    !$OMP critical(md_force_reduce)
    f_com = f_com + f_loc
    tau_lab = tau_lab + t_loc
    !$OMP end critical(md_force_reduce)
    deallocate(f_loc, t_loc, fj_b)
end if
deallocate(x_j)
!$OMP end parallel

vol = boxL(1) * boxL(2) * boxL(3)
if (use_soft) then
    e_tail = 0.0_wp
else
    e_tail = c_tail / vol
end if
e_pot = e_vv + e_sv + e_tail
has_overlap = (ovlp_cnt > 0)
end subroutine eval_md_forces


!!---- Initial 2-stage rigid-body box relaxation (soft-core untangle + exact descent)
subroutine relax_box_rigid(sol, slv, nslv, com_s, rot_s, boxL, rcut, rskin, c_tail, nthr, e_fin)
implicit none
type(solute_param_t), intent(in) :: sol
type(solvent_model_t), intent(in) :: slv
integer, intent(in) :: nslv, nthr
real(wp), intent(inout) :: com_s(3, nslv), rot_s(3, 3, nslv)
real(wp), intent(in) :: boxL(3), rcut, rskin, c_tail
real(wp), intent(out) :: e_fin

type(md_nblist_t) :: nb
real(wp), allocatable :: u_site(:,:,:), r_site(:,:,:), f_com(:,:), tau_lab(:,:)
real(wp), allocatable :: com_try(:,:), rot_try(:,:,:), f_try(:,:), t_try(:,:)
real(wp) :: e_cur, e_try, step_t, step_r, fnrm, tnrm, fmax, tmax, w_rot(3), dR(3, 3), delta2
integer :: iter, iw, istage, nmax
logical :: ovlp

allocate(u_site(3, slv%nsite, nslv), r_site(3, slv%nsite, nslv))
allocate(f_com(3, nslv), tau_lab(3, nslv), com_try(3, nslv), rot_try(3, 3, nslv))
allocate(f_try(3, nslv), t_try(3, nslv))

call rigid_update_sites(slv, nslv, com_s, rot_s, u_site, r_site)
call nblist_build(sol, slv, nslv, com_s, boxL, rcut, rskin, nthr, nb)

do istage = 1, 2
    if (istage == 1) then
        ! Stage 1: brief soft-core untangling for bulky/non-aqueous solvents
        if (slv%isolv_id == 1) cycle
        delta2 = 1.0_wp; nmax = 80; step_t = 0.08_wp; step_r = 0.12_wp
    else
        ! Stage 2: exact potential rigid-body relaxation
        delta2 = 0.0_wp; nmax = 220; step_t = 0.04_wp; step_r = 0.06_wp
    end if

    call eval_md_forces(sol, slv, nslv, com_s, u_site, r_site, boxL, rcut, c_tail, nb, nthr, &
                        e_cur, f_com, tau_lab, .true., ovlp, soft_delta2_opt=delta2)

    do iter = 1, nmax
        fmax = 0.0_wp; tmax = 0.0_wp
        do iw = 1, nslv
            fnrm = sqrt(dot_product(f_com(:, iw), f_com(:, iw)))
            tnrm = sqrt(dot_product(tau_lab(:, iw), tau_lab(:, iw)))
            if (fnrm > fmax) fmax = fnrm
            if (tnrm > tmax) tmax = tnrm
        end do
        if (fmax < 15.0_wp .and. tmax < 15.0_wp .and. .not. ovlp .and. istage == 2) exit

        do iw = 1, nslv
            fnrm = sqrt(dot_product(f_com(:, iw), f_com(:, iw)))
            if (fnrm > 1.0D-12) then
                com_try(:, iw) = com_s(:, iw) + min(step_t, step_t * fnrm / max(1.0_wp, fmax)) * (f_com(:, iw) / fnrm)
            else
                com_try(:, iw) = com_s(:, iw)
            end if
            tnrm = sqrt(dot_product(tau_lab(:, iw), tau_lab(:, iw)))
            if (slv%n_rot_dof > 0 .and. tnrm > 1.0D-12) then
                w_rot = min(step_r, step_r * tnrm / max(1.0_wp, tmax)) * (tau_lab(:, iw) / tnrm)
                call rodrigues_mat(w_rot, dR)
                rot_try(:, :, iw) = matmul(dR, rot_s(:, :, iw))
                call reorth_rot3(rot_try(:, :, iw))
            else
                rot_try(:, :, iw) = rot_s(:, :, iw)
            end if
        end do

        call rigid_update_sites(slv, nslv, com_try, rot_try, u_site, r_site)
        if (nblist_needs_rebuild(nslv, com_try, boxL, rskin, nb)) then
            call nblist_build(sol, slv, nslv, com_try, boxL, rcut, rskin, nthr, nb)
        end if
        call eval_md_forces(sol, slv, nslv, com_try, u_site, r_site, boxL, rcut, c_tail, nb, nthr, &
                            e_try, f_try, t_try, .true., ovlp, soft_delta2_opt=delta2)

        if (e_try < e_cur) then
            com_s = com_try; rot_s = rot_try; f_com = f_try; tau_lab = t_try
            e_cur = e_try
            step_t = min(0.15_wp, step_t * 1.15_wp)
            step_r = min(0.22_wp, step_r * 1.15_wp)
        else
            step_t = step_t * 0.5_wp
            step_r = step_r * 0.5_wp
            call rigid_update_sites(slv, nslv, com_s, rot_s, u_site, r_site)
            if (step_t < 1.0D-5) exit
        end if
    end do
end do

call wrap_coms_pbc(nslv, com_s, boxL)
e_fin = e_cur
call nblist_free(nb)
deallocate(u_site, r_site, f_com, tau_lab, com_try, rot_try, f_try, t_try)
end subroutine relax_box_rigid


!!---- Main NPT MD Engine: Symplectic DLM Rigid-Body BAOAB + Isotropic MC Barostat
subroutine run_npt_md(sol, slv, ctrl, cache, ierr)
implicit none
type(solute_param_t), intent(in) :: sol
type(solvent_model_t), intent(inout) :: slv
type(solv_ctrl_t), intent(in) :: ctrl
type(md_cache_t), intent(out) :: cache
integer, intent(out) :: ierr

type(rng_state_t) :: rng
type(md_nblist_t) :: nb
real(wp) :: boxL(3), boxL_try(3), c_tail, e_init, e_pot, e_try, e_kin, temp_inst, dens_inst
real(wp) :: dt, half_dt, c1, c2, sig_v, sig_pi(3), kt_kcal, inv_kt, dv_max
real(wp) :: vol_old, vol_new, s_fac, w_acc, acc_rate, t_cur, tau_b(3)
real(wp) :: sum_T, sum_D, sum_E, sum_sol_mass
integer :: nslv, nstep_tot, nstep_eq, nstep_prod, nsnap, snap_stride, next_snap, isamp
integer :: istep, iw, a, n_att, n_acc, n_win_att, n_win_acc, i_prog, iu_md, ios, m_dof
integer :: md_stride, nmd_out
logical :: ovlp, rebuilt_try, write_md
real(wp), allocatable :: com_s(:,:), com_try(:,:), rot_s(:,:,:), v_com(:,:), pi_b(:,:)
real(wp), allocatable :: u_site(:,:,:), r_site(:,:,:), r_try(:,:,:), f_com(:,:), tau_lab(:,:)
real(wp), allocatable :: f_dum(:,:), t_dum(:,:)

call md_cache_free(cache)
ierr = 0
call rng_seed(rng, ctrl%rng_seed)
call solvent_build_pair_tables(sol, slv)

! Step 1: Build orthogonal box and pack rigid solvent molecules
call pack_solvent_box(sol, slv, ctrl, rng, boxL, nslv, com_s, rot_s, ierr)
if (ierr /= 0) return

c_tail = calc_lj_tail_coeff(sol, slv, nslv, ctrl%rcut_ang)
if (ctrl%verbose) then
    write(*, "(/,a,f6.2,' x ',f6.2,' x ',f6.2,a,i0,a,i0,a)") &
          " Periodic box: ", boxL(1), boxL(2), boxL(3), " A (", nslv, " solvents, ", &
          sol%nsol + slv%nsite * nslv, " atoms)"
    write(*, "(a)") " Performing initial rigid-body box relaxation..."
end if

! Step 2: Initial rigid-body box relaxation
call relax_box_rigid(sol, slv, nslv, com_s, rot_s, boxL, ctrl%rcut_ang, ctrl%rskin_ang, &
                     c_tail, max(1, ctrl%nthr), e_init)
if (ctrl%verbose) then
    write(*, "(a,f12.2,a)") " Initial relaxation finished, E_pot =", e_init, " kcal/mol"
end if

! Step 3: Initialize rigid-body BAOAB Langevin state and draw Maxwell-Boltzmann (v, pi)
dt      = ctrl%dt_ps
half_dt = 0.5_wp * dt
kt_kcal = KB_KCAL_MD * ctrl%temp_k
inv_kt  = 1.0_wp / max(1.0D-12, kt_kcal)
c1      = exp(-ctrl%gamma_ps * dt)
c2      = sqrt(max(0.0_wp, 1.0_wp - c1 * c1))
sig_v   = sqrt(kt_kcal * F2ACC_MD * slv%inv_mass)
sig_pi  = 0.0_wp
do a = 1, slv%n_rot_dof
    sig_pi(a) = sqrt(kt_kcal * F2ACC_MD * slv%inertia(a))
end do
m_dof = slv%n_dof * nslv

allocate(com_try(3, nslv), v_com(3, nslv), pi_b(3, nslv))
allocate(u_site(3, slv%nsite, nslv), r_site(3, slv%nsite, nslv), r_try(3, slv%nsite, nslv))
allocate(f_com(3, nslv), tau_lab(3, nslv), f_dum(1, 1), t_dum(1, 1))

v_com = 0.0_wp; pi_b = 0.0_wp
do iw = 1, nslv
    do a = 1, 3
        v_com(a, iw) = sig_v * rng_gauss(rng)
    end do
    do a = 1, slv%n_rot_dof
        pi_b(a, iw) = sig_pi(a) * rng_gauss(rng)
    end do
end do

nstep_tot  = max(100, nint(ctrl%t_total_ps / dt))
nstep_eq   = max(0, min(nstep_tot - 50, nint(ctrl%t_eq_ps / dt)))
nstep_prod = nstep_tot - nstep_eq
nsnap      = max(1, min(ctrl%nsample, nstep_prod))
snap_stride = max(1, nstep_prod / nsnap)
next_snap   = nstep_eq + snap_stride

allocate(cache%com_fin(3, nslv), cache%rot_fin(3, 3, nslv))
allocate(cache%boxL_snap(3, nsnap), cache%t_snap(nsnap))
allocate(cache%com_snap(3, nslv, nsnap), cache%rot_snap(3, 3, nslv, nsnap))
cache%nslv = nslv; cache%nsite = slv%nsite; cache%nsnap = 0; cache%nmd_frames = 0

! Optional full MD box trajectory output (multi-frame PDB with per-frame CRYST1 cell)
md_stride = max(1, nstep_tot / max(50, nsnap))
nmd_out = 0
write_md = ctrl%save_md_traj .and. (len_trim(ctrl%md_traj_file) > 0)
if (write_md) then
    open(newunit=iu_md, file=trim(ctrl%md_traj_file), status="replace", action="write", iostat=ios)
    if (ios /= 0) then
        write_md = .false.
    else
        nmd_out = 1
        call write_md_frame_pdb(iu_md, nmd_out, sol, slv, nslv, com_s, rot_s, boxL, 0.0_wp, e_init, .true.)
    end if
end if

! Initial site coordinates, neighbor list, and forces/torques
call rigid_update_sites(slv, nslv, com_s, rot_s, u_site, r_site)
call nblist_build(sol, slv, nslv, com_s, boxL, ctrl%rcut_ang, ctrl%rskin_ang, max(1, ctrl%nthr), nb)
call eval_md_forces(sol, slv, nslv, com_s, u_site, r_site, boxL, ctrl%rcut_ang, c_tail, nb, &
                    max(1, ctrl%nthr), e_pot, f_com, tau_lab, .true., ovlp)

sum_sol_mass = 0.0_wp
do a = 1, sol%nsol
    sum_sol_mass = sum_sol_mass + elem_mass_amu(sol%eleidx(a))
end do

dv_max = 0.015_wp * boxL(1) * boxL(2) * boxL(3)
n_att = 0; n_acc = 0; n_win_att = 0; n_win_acc = 0
sum_T = 0.0_wp; sum_D = 0.0_wp; sum_E = 0.0_wp; isamp = 0
i_prog = max(1, nstep_tot / 10)

if (ctrl%verbose) then
    write(*, "(/,a,f6.1,a,f5.1,a,f6.2,a,f5.2,a)") " Running NPT MD (", ctrl%t_total_ps, &
          " ps, eq ", ctrl%t_eq_ps, " ps) at T =", ctrl%temp_k, " K, P =", ctrl%press_atm, " atm..."
    write(*, "(a)") "  Time(ps)     T(K)  Dens(g/cm3)       Box (A)         E_pot(kcal/mol)"
end if

! Step 4: Main NPT MD Loop (Symplectic DLM Rigid-Body BAOAB + Isotropic MC Barostat)
do istep = 1, nstep_tot
    ! B: half-step translational & rotational momentum kick
    !$OMP parallel do default(none) shared(nslv, slv, rot_s, v_com, pi_b, f_com, tau_lab, half_dt) &
    !$OMP private(iw, tau_b) schedule(static) num_threads(max(1, ctrl%nthr))
    do iw = 1, nslv
        v_com(:, iw) = v_com(:, iw) + (half_dt * F2ACC_MD * slv%inv_mass) * f_com(:, iw)
        if (slv%n_rot_dof > 0) then
            tau_b = matmul(transpose(rot_s(:, :, iw)), tau_lab(:, iw))
            pi_b(1:slv%n_rot_dof, iw) = pi_b(1:slv%n_rot_dof, iw) + &
                                        (half_dt * F2ACC_MD) * tau_b(1:slv%n_rot_dof)
        end if
    end do
    !$OMP end parallel do

    ! A: first half-step free translation & DLM free-rotor propagation
    !$OMP parallel do default(none) shared(nslv, slv, com_s, rot_s, v_com, pi_b, half_dt) &
    !$OMP private(iw) schedule(static) num_threads(max(1, ctrl%nthr))
    do iw = 1, nslv
        com_s(:, iw) = com_s(:, iw) + half_dt * v_com(:, iw)
        call rigid_free_rot_step(slv, rot_s(:, :, iw), pi_b(:, iw), half_dt)
    end do
    !$OMP end parallel do

    ! O: Exact Ornstein-Uhlenbeck Langevin thermostat (serial deterministic PRNG)
    if (ctrl%gamma_ps > 0.0_wp) then
        do iw = 1, nslv
            do a = 1, 3
                v_com(a, iw) = c1 * v_com(a, iw) + c2 * sig_v * rng_gauss(rng)
            end do
            do a = 1, slv%n_rot_dof
                pi_b(a, iw) = c1 * pi_b(a, iw) + c2 * sig_pi(a) * rng_gauss(rng)
            end do
        end do
    end if

    ! A: second half-step free translation & DLM free-rotor propagation
    !$OMP parallel do default(none) shared(nslv, slv, com_s, rot_s, v_com, pi_b, half_dt) &
    !$OMP private(iw) schedule(static) num_threads(max(1, ctrl%nthr))
    do iw = 1, nslv
        com_s(:, iw) = com_s(:, iw) + half_dt * v_com(:, iw)
        call rigid_free_rot_step(slv, rot_s(:, :, iw), pi_b(:, iw), half_dt)
    end do
    !$OMP end parallel do

    ! Periodic wrap & rotation matrix re-orthonormalization every 100 steps
    if (mod(istep, 100) == 0) then
        call wrap_coms_pbc(nslv, com_s, boxL)
        do iw = 1, nslv
            call reorth_rot3(rot_s(:, :, iw))
        end do
        call nblist_build(sol, slv, nslv, com_s, boxL, ctrl%rcut_ang, ctrl%rskin_ang, max(1, ctrl%nthr), nb)
    else if (nblist_needs_rebuild(nslv, com_s, boxL, ctrl%rskin_ang, nb)) then
        call nblist_build(sol, slv, nslv, com_s, boxL, ctrl%rcut_ang, ctrl%rskin_ang, max(1, ctrl%nthr), nb)
    end if

    call rigid_update_sites(slv, nslv, com_s, rot_s, u_site, r_site)
    call eval_md_forces(sol, slv, nslv, com_s, u_site, r_site, boxL, ctrl%rcut_ang, c_tail, nb, &
                        max(1, ctrl%nthr), e_pot, f_com, tau_lab, .true., ovlp)

    ! B: second half-step translational & rotational momentum kick
    !$OMP parallel do default(none) shared(nslv, slv, rot_s, v_com, pi_b, f_com, tau_lab, half_dt) &
    !$OMP private(iw, tau_b) schedule(static) num_threads(max(1, ctrl%nthr))
    do iw = 1, nslv
        v_com(:, iw) = v_com(:, iw) + (half_dt * F2ACC_MD * slv%inv_mass) * f_com(:, iw)
        if (slv%n_rot_dof > 0) then
            tau_b = matmul(transpose(rot_s(:, :, iw)), tau_lab(:, iw))
            pi_b(1:slv%n_rot_dof, iw) = pi_b(1:slv%n_rot_dof, iw) + &
                                        (half_dt * F2ACC_MD) * tau_b(1:slv%n_rot_dof)
        end if
    end do
    !$OMP end parallel do

    ! Isotropic Monte Carlo (MC) Barostat volume move (scales molecule COMs rigidly)
    if (ctrl%nbaro_step > 0 .and. mod(istep, ctrl%nbaro_step) == 0 .and. ctrl%press_atm > 0.0_wp) then
        vol_old = boxL(1) * boxL(2) * boxL(3)
        vol_new = vol_old + (2.0_wp * rng_u01(rng) - 1.0_wp) * dv_max
        if (vol_new > 0.0_wp) then
            s_fac = (vol_new / vol_old) ** (1.0_wp / 3.0_wp)
            boxL_try = s_fac * boxL
            if (minval(boxL_try) >= 2.0_wp * (ctrl%rcut_ang + 2.0_wp * slv%rmol) + 0.1_wp) then
                com_try = s_fac * com_s
                do iw = 1, nslv
                    do a = 1, slv%nsite
                        r_try(:, a, iw) = com_try(:, iw) + u_site(:, a, iw)
                    end do
                end do
                rebuilt_try = nblist_needs_rebuild(nslv, com_try, boxL_try, ctrl%rskin_ang, nb)
                if (rebuilt_try) then
                    call nblist_build(sol, slv, nslv, com_try, boxL_try, ctrl%rcut_ang, &
                                      ctrl%rskin_ang, max(1, ctrl%nthr), nb)
                end if
                call eval_md_forces(sol, slv, nslv, com_try, u_site, r_try, boxL_try, ctrl%rcut_ang, &
                                    c_tail, nb, max(1, ctrl%nthr), e_try, f_dum, t_dum, .false., ovlp)
                n_att = n_att + 1; n_win_att = n_win_att + 1
                w_acc = -inv_kt * ((e_try - e_pot) + ctrl%press_atm * ATM_A3_TO_KCAL * (vol_new - vol_old)) + &
                        real(nslv, wp) * log(vol_new / vol_old)
                if ((.not. ovlp) .and. (w_acc >= 0.0_wp .or. log(max(1.0D-30, rng_u01(rng))) < w_acc)) then
                    com_s = com_try; r_site = r_try; boxL = boxL_try; e_pot = e_try
                    n_acc = n_acc + 1; n_win_acc = n_win_acc + 1
                    call eval_md_forces(sol, slv, nslv, com_s, u_site, r_site, boxL, ctrl%rcut_ang, &
                                        c_tail, nb, max(1, ctrl%nthr), e_pot, f_com, tau_lab, .true., ovlp)
                else if (rebuilt_try) then
                    call nblist_build(sol, slv, nslv, com_s, boxL, ctrl%rcut_ang, ctrl%rskin_ang, &
                                      max(1, ctrl%nthr), nb)
                end if
                if (istep <= nstep_eq .and. n_win_att >= 10) then
                    acc_rate = real(n_win_acc, wp) / real(n_win_att, wp)
                    if (acc_rate < 0.25_wp) then
                        dv_max = max(1.0D-4 * vol_old, dv_max * 0.85_wp)
                    else if (acc_rate > 0.75_wp) then
                        dv_max = min(0.10_wp * vol_old, dv_max * 1.15_wp)
                    end if
                    n_win_att = 0; n_win_acc = 0
                end if
            end if
        end if
    end if

    ! Production statistics & snapshot caching
    if (istep > nstep_eq) then
        if (mod(istep - nstep_eq, 50) == 0) then
            e_kin = calc_rigid_ke(slv, nslv, v_com, pi_b)
            temp_inst = 2.0_wp * e_kin / (real(m_dof, wp) * KB_KCAL_MD)
            dens_inst = (sum_sol_mass + real(nslv, wp) * slv%mol_mass) / &
                        (DENS_NA_CONV * boxL(1) * boxL(2) * boxL(3))
            sum_T = sum_T + temp_inst
            sum_D = sum_D + dens_inst
            sum_E = sum_E + e_pot
            isamp = isamp + 1
        end if

        if (istep >= next_snap .and. cache%nsnap < nsnap) then
            cache%nsnap = cache%nsnap + 1
            cache%t_snap(cache%nsnap) = real(istep, wp) * dt
            cache%boxL_snap(:, cache%nsnap) = boxL
            cache%com_snap(:, :, cache%nsnap) = com_s
            cache%rot_snap(:, :, :, cache%nsnap) = rot_s
            call wrap_coms_pbc(nslv, cache%com_snap(:, :, cache%nsnap), boxL)
            next_snap = next_snap + snap_stride
        end if
    end if

    ! Optional full MD trajectory frame output (equilibration + production with live CRYST1)
    if (write_md .and. (mod(istep, md_stride) == 0 .or. istep == nstep_tot)) then
        nmd_out = nmd_out + 1
        call write_md_frame_pdb(iu_md, nmd_out, sol, slv, nslv, com_s, rot_s, boxL, &
                                real(istep, wp) * dt, e_pot, .true.)
    end if

    ! Progress display
    if (ctrl%verbose .and. (mod(istep, i_prog) == 0 .or. istep == nstep_tot)) then
        e_kin = calc_rigid_ke(slv, nslv, v_com, pi_b)
        temp_inst = 2.0_wp * e_kin / (real(m_dof, wp) * KB_KCAL_MD)
        dens_inst = (sum_sol_mass + real(nslv, wp) * slv%mol_mass) / &
                    (DENS_NA_CONV * boxL(1) * boxL(2) * boxL(3))
        t_cur = real(istep, wp) * dt
        write(*, "(f10.2,f9.2,f12.4,3x,f6.2,'x',f6.2,'x',f6.2,f16.2)") &
              t_cur, temp_inst, dens_inst, boxL(1), boxL(2), boxL(3), e_pot
    end if
end do

if (write_md) then
    write(iu_md, "(a)") "END"
    close(iu_md)
    cache%nmd_frames = nmd_out
end if

call wrap_coms_pbc(nslv, com_s, boxL)
cache%boxL_fin = boxL
cache%com_fin  = com_s
cache%rot_fin  = rot_s
cache%valid    = (cache%nsnap > 0)
if (isamp > 0) then
    cache%avg_temp = sum_T / real(isamp, wp)
    cache%avg_dens = sum_D / real(isamp, wp)
    cache%avg_epot = sum_E / real(isamp, wp)
end if
if (n_att > 0) cache%baro_acc = 100.0_wp * real(n_acc, wp) / real(n_att, wp)

if (ctrl%verbose) then
    write(*, "(a,f6.2,a,f6.4,a,f4.1,a,i0,a)") " Production avg: T = ", cache%avg_temp, &
          " K, dens = ", cache%avg_dens, " g/cm3, MC acc = ", cache%baro_acc, &
          "% (", cache%nsnap, " frames)"
end if

call nblist_free(nb)
deallocate(com_s, com_try, rot_s, v_com, pi_b, u_site, r_site, r_try, f_com, tau_lab, f_dum, t_dum)
end subroutine run_npt_md


pure real(wp) function calc_rigid_ke(slv, nslv, v_com, pi_b) result(e_kin)
implicit none
type(solvent_model_t), intent(in) :: slv
integer, intent(in) :: nslv
real(wp), intent(in) :: v_com(3, nslv), pi_b(3, nslv)
integer :: iw, a
real(wp) :: ke_t, ke_r
ke_t = 0.0_wp; ke_r = 0.0_wp
do iw = 1, nslv
    ke_t = ke_t + dot_product(v_com(:, iw), v_com(:, iw))
    do a = 1, slv%n_rot_dof
        ke_r = ke_r + pi_b(a, iw) * pi_b(a, iw) * slv%inv_inertia(a)
    end do
end do
e_kin = 0.5_wp * KE2KCAL_MD * (slv%mol_mass * ke_t + ke_r)
end function calc_rigid_ke


!!==============================================================================
!! Section 5: Whole-Box Periodic Quenching (6-DOF L-BFGS), Ranking & Extraction
!!==============================================================================

!!---- Exact C1-smooth periodic box energy & 6-DOF rigid-body gradient
!!     Uses force-shifted multi-site LJ 12-6 + force-shifted Reaction Field:
!!     both energy and derivative vanish smoothly at r = rcut for ANY eps_rf.
subroutine eval_box_pbc_6dof(sol, slv, nw, com_s, rot_s, boxL, rcut, nb, e_ss, e_vv, g6, ok_geom)
implicit none
type(solute_param_t), intent(in) :: sol
type(solvent_model_t), intent(in) :: slv
type(md_nblist_t), intent(in) :: nb
integer, intent(in) :: nw
real(wp), intent(in) :: com_s(3, nw), rot_s(3, 3, nw), boxL(3), rcut
real(wp), intent(out) :: e_ss, e_vv, g6(6, nw)
logical, intent(out) :: ok_geom

real(wp), parameter :: R2_GUARD = 0.04_wp
real(wp) :: invL(3), rc2, inv_rc, inv_rc2, inv_rc6, inv_rc12, k_rf, c_rf, g_rf_c
real(wp) :: eps4, s6, s12, vc_lj, gc_lj, qij, sh(3), d(3), r2, r, inv_r2, inv_r, sr6, sr12
real(wp) :: fac, gvec(3), r_s(3), gi_a(3)
integer :: iw, jw, k, is, a, b, ns
real(wp), allocatable :: u_site(:,:,:), r_pos(:,:,:), x_j(:,:), gj_b(:,:)

ns = slv%nsite
allocate(u_site(3, ns, nw), r_pos(3, ns, nw), x_j(3, ns), gj_b(3, ns))

invL = 1.0_wp / boxL
rc2 = rcut * rcut
inv_rc = 1.0_wp / rcut
inv_rc2 = inv_rc * inv_rc
inv_rc6 = inv_rc2 * inv_rc2 * inv_rc2
inv_rc12 = inv_rc6 * inv_rc6
call rf_constants(rcut, slv%eps_rf, k_rf, c_rf, g_rf_c)

do iw = 1, nw
    do a = 1, ns
        u_site(:, a, iw) = matmul(rot_s(:, :, iw), slv%body_xyz(:, a))
        r_pos(:, a, iw)  = com_s(:, iw) + u_site(:, a, iw)
    end do
end do

e_ss = 0.0_wp; e_vv = 0.0_wp; g6 = 0.0_wp; ok_geom = .true.

do iw = 1, nw
    ! 1. Solvent-solvent pairs (iw < jw)
    do k = nb%vv_off(iw), nb%vv_off(iw + 1) - 1
        jw = nb%vv_nbr(k)
        sh = -boxL * anint((com_s(:, jw) - com_s(:, iw)) * invL)
        do b = 1, ns
            x_j(:, b) = r_pos(:, b, jw) + sh
        end do
        gj_b = 0.0_wp

        do a = 1, ns
            gi_a = 0.0_wp
            do b = 1, ns
                if ((.not. slv%ss_has_lj(a, b)) .and. (.not. slv%ss_has_q(a, b))) cycle
                d = x_j(:, b) - r_pos(:, a, iw)
                r2 = d(1)*d(1) + d(2)*d(2) + d(3)*d(3)
                if (r2 >= rc2) cycle
                if (r2 < R2_GUARD) then
                    ok_geom = .false.; e_vv = 1.0D20; g6 = 0.0_wp
                    deallocate(u_site, r_pos, x_j, gj_b); return
                end if
                inv_r2 = 1.0_wp / r2
                inv_r  = sqrt(inv_r2)
                r      = r2 * inv_r
                fac    = 0.0_wp

                if (slv%ss_has_lj(a, b)) then
                    eps4  = slv%ss_eps4(a, b)
                    s6    = slv%ss_sig6(a, b)
                    s12   = s6 * s6
                    vc_lj = eps4 * (s12 * inv_rc12 - s6 * inv_rc6)
                    gc_lj = eps4 * (-12.0_wp * s12 * inv_rc12 + 6.0_wp * s6 * inv_rc6) * inv_rc
                    sr6   = s6 * inv_r2 * inv_r2 * inv_r2
                    sr12  = sr6 * sr6
                    e_vv  = e_vv + (eps4 * (sr12 - sr6) - vc_lj - (r - rcut) * gc_lj)
                    fac   = fac + eps4 * (-12.0_wp * sr12 + 6.0_wp * sr6) * inv_r2 - gc_lj * inv_r
                end if
                if (slv%ss_has_q(a, b)) then
                    qij  = slv%ss_qij(a, b)
                    e_vv = e_vv + qij * (inv_r + k_rf * r2 - c_rf - (r - rcut) * g_rf_c)
                    fac  = fac + qij * (-inv_r * inv_r2 + 2.0_wp * k_rf - g_rf_c * inv_r)
                end if

                gvec = fac * d
                gj_b(:, b) = gj_b(:, b) + gvec
                gi_a = gi_a - gvec
            end do
            g6(1:3, iw) = g6(1:3, iw) + gi_a
            g6(4:6, iw) = g6(4:6, iw) + cross3(u_site(:, a, iw), gi_a)
        end do

        do b = 1, ns
            g6(1:3, jw) = g6(1:3, jw) + gj_b(:, b)
            g6(4:6, jw) = g6(4:6, jw) + cross3(u_site(:, b, jw), gj_b(:, b))
        end do
    end do

    ! 2. Frozen solute - solvent pairs
    do k = nb%sv_off(iw), nb%sv_off(iw + 1) - 1
        is = nb%sv_nbr(k)
        r_s = sol%xyz_box(:, is)
        sh = -boxL * anint((com_s(:, iw) - r_s) * invL)

        do a = 1, ns
            if ((.not. slv%sw_has_lj(is, a)) .and. (.not. slv%sw_has_q(is, a))) cycle
            d = (r_pos(:, a, iw) + sh) - r_s
            r2 = d(1)*d(1) + d(2)*d(2) + d(3)*d(3)
            if (r2 >= rc2) cycle
            if (r2 < R2_GUARD) then
                ok_geom = .false.; e_ss = 1.0D20; g6 = 0.0_wp
                deallocate(u_site, r_pos, x_j, gj_b); return
            end if
            inv_r2 = 1.0_wp / r2
            inv_r  = sqrt(inv_r2)
            r      = r2 * inv_r
            fac    = 0.0_wp

            if (slv%sw_has_lj(is, a)) then
                eps4  = slv%sw_eps4(is, a)
                s6    = slv%sw_sig6(is, a)
                s12   = s6 * s6
                vc_lj = eps4 * (s12 * inv_rc12 - s6 * inv_rc6)
                gc_lj = eps4 * (-12.0_wp * s12 * inv_rc12 + 6.0_wp * s6 * inv_rc6) * inv_rc
                sr6   = s6 * inv_r2 * inv_r2 * inv_r2
                sr12  = sr6 * sr6
                e_ss  = e_ss + (eps4 * (sr12 - sr6) - vc_lj - (r - rcut) * gc_lj)
                fac   = fac + eps4 * (-12.0_wp * sr12 + 6.0_wp * sr6) * inv_r2 - gc_lj * inv_r
            end if
            if (slv%sw_has_q(is, a)) then
                qij  = slv%sw_qij(is, a)
                e_ss = e_ss + qij * (inv_r + k_rf * r2 - c_rf - (r - rcut) * g_rf_c)
                fac  = fac + qij * (-inv_r * inv_r2 + 2.0_wp * k_rf - g_rf_c * inv_r)
            end if

            gvec = fac * d
            g6(1:3, iw) = g6(1:3, iw) + gvec
            g6(4:6, iw) = g6(4:6, iw) + cross3(u_site(:, a, iw), gvec)
        end do
    end do
end do

deallocate(u_site, r_pos, x_j, gj_b)
end subroutine eval_box_pbc_6dof


!!---- Exact no-cutoff 0D cluster energy (diagnostic solute-solvent & solvent-solvent breakdown)
subroutine eval_cluster_0d_energy(sol, slv, nw, r_pos, e_ss, e_vv)
implicit none
type(solute_param_t), intent(in) :: sol
type(solvent_model_t), intent(in) :: slv
integer, intent(in) :: nw
real(wp), intent(in) :: r_pos(3, slv%nsite, nw)
real(wp), intent(out) :: e_ss, e_vv

real(wp) :: d(3), r2, inv_r2, sr6, sr12
integer :: iw, jw, is, a, b, ns

ns = slv%nsite
e_ss = 0.0_wp; e_vv = 0.0_wp

do iw = 1, nw
    do is = 1, sol%nsol
        do a = 1, ns
            if ((.not. slv%sw_has_lj(is, a)) .and. (.not. slv%sw_has_q(is, a))) cycle
            d = r_pos(:, a, iw) - sol%xyz_box(:, is)
            r2 = max(0.04_wp, d(1)*d(1) + d(2)*d(2) + d(3)*d(3))
            inv_r2 = 1.0_wp / r2
            if (slv%sw_has_lj(is, a)) then
                sr6 = slv%sw_sig6(is, a) * inv_r2 * inv_r2 * inv_r2
                sr12 = sr6 * sr6
                e_ss = e_ss + slv%sw_eps4(is, a) * (sr12 - sr6)
            end if
            if (slv%sw_has_q(is, a)) then
                e_ss = e_ss + slv%sw_qij(is, a) * sqrt(inv_r2)
            end if
        end do
    end do
end do

do iw = 1, nw - 1
    do jw = iw + 1, nw
        do a = 1, ns
            do b = 1, ns
                if ((.not. slv%ss_has_lj(a, b)) .and. (.not. slv%ss_has_q(a, b))) cycle
                d = r_pos(:, b, jw) - r_pos(:, a, iw)
                r2 = max(0.04_wp, d(1)*d(1) + d(2)*d(2) + d(3)*d(3))
                inv_r2 = 1.0_wp / r2
                if (slv%ss_has_lj(a, b)) then
                    sr6 = slv%ss_sig6(a, b) * inv_r2 * inv_r2 * inv_r2
                    sr12 = sr6 * sr6
                    e_vv = e_vv + slv%ss_eps4(a, b) * (sr12 - sr6)
                end if
                if (slv%ss_has_q(a, b)) then
                    e_vv = e_vv + slv%ss_qij(a, b) * sqrt(inv_r2)
                end if
            end do
        end do
    end do
end do
end subroutine eval_cluster_0d_energy


!!---- Whole-box periodic rigid-body 6-DOF L-BFGS minimizer (inherent-structure quench)
subroutine minimize_box_pbc_rigid(sol, slv, nw, boxL, rcut, com_io, rot_io, &
                                  e_tot, e_ss, e_vv, grms_out, niter_out)
implicit none
type(solute_param_t), intent(in) :: sol
type(solvent_model_t), intent(in) :: slv
integer, intent(in) :: nw
real(wp), intent(in) :: boxL(3), rcut
real(wp), intent(inout) :: com_io(3, nw), rot_io(3, 3, nw)
real(wp), intent(out) :: e_tot, e_ss, e_vv, grms_out
integer, intent(out) :: niter_out

integer, parameter :: M_HIST = 10, MAX_ITER = 300, MAX_LS = 16
real(wp), parameter :: TOL_GRMS   = 0.08_wp
real(wp), parameter :: MAX_DTRANS = 0.25_wp
real(wp), parameter :: MAX_DROT   = 0.35_wp
real(wp), parameter :: C1_ARMIJO  = 1.0D-4

type(md_nblist_t) :: nb
integer :: ndof, ndof_eff, iter, hist_cnt, hist_ptr, idx, k, ils, iw
real(wp) :: rskin_eff, e_cur, e_try, ess_try, evv_try, dg, alpha, step_scl, dn, rn, max_s
real(wp) :: sy, yy, gamma_h, beta_v, dR(3, 3)
logical :: ok_g, accepted
real(wp), allocatable :: com_c(:,:), R_c(:,:,:), com_t(:,:), R_t(:,:,:)
real(wp), allocatable :: g_c(:,:), g_t(:,:), p_dir(:,:), q_vec(:)
real(wp), allocatable :: s_hist(:,:), y_hist(:,:), rho_hist(:), alpha_h(:)
real(wp), allocatable :: s_vec(:), y_vec(:)

ndof = 6 * nw
ndof_eff = max(1, slv%n_dof * nw)
allocate(com_c(3, nw), R_c(3, 3, nw), com_t(3, nw), R_t(3, 3, nw))
allocate(g_c(6, nw), g_t(6, nw), p_dir(6, nw), q_vec(ndof))
allocate(s_hist(ndof, M_HIST), y_hist(ndof, M_HIST), rho_hist(M_HIST), alpha_h(M_HIST))
allocate(s_vec(ndof), y_vec(ndof))

com_c = com_io; R_c = rot_io

rskin_eff = max(0.35_wp, min(1.2_wp, 0.495_wp * minval(boxL) - (rcut + 2.0_wp * slv%rmol)))
call nblist_build(sol, slv, nw, com_c, boxL, rcut, rskin_eff, 1, nb)
call eval_box_pbc_6dof(sol, slv, nw, com_c, R_c, boxL, rcut, nb, e_ss, e_vv, g_c, ok_g)
e_cur = e_ss + e_vv
grms_out = sqrt(sum(g_c * g_c) / real(ndof_eff, wp))
niter_out = 0
hist_cnt = 0; hist_ptr = 0; gamma_h = 1.0_wp

do iter = 1, MAX_ITER
    if (grms_out < TOL_GRMS) exit

    q_vec = reshape(g_c, (/ ndof /))
    if (hist_cnt > 0) then
        do k = 0, hist_cnt - 1
            idx = mod(hist_ptr - 1 - k + M_HIST * 10, M_HIST) + 1
            alpha_h(idx) = rho_hist(idx) * dot_product(s_hist(:, idx), q_vec)
            q_vec = q_vec - alpha_h(idx) * y_hist(:, idx)
        end do
        q_vec = gamma_h * q_vec
        do k = hist_cnt - 1, 0, -1
            idx = mod(hist_ptr - 1 - k + M_HIST * 10, M_HIST) + 1
            beta_v = rho_hist(idx) * dot_product(y_hist(:, idx), q_vec)
            q_vec = q_vec + s_hist(:, idx) * (alpha_h(idx) - beta_v)
        end do
    end if
    p_dir = -reshape(q_vec, (/ 6, nw /))

    dg = sum(g_c * p_dir)
    if (dg >= 0.0_wp) then
        hist_cnt = 0; hist_ptr = 0; gamma_h = 1.0_wp
        p_dir = -g_c
        dg = -sum(g_c * g_c)
    end if

    max_s = 1.0_wp
    do iw = 1, nw
        dn = sqrt(dot_product(p_dir(1:3, iw), p_dir(1:3, iw)))
        rn = sqrt(dot_product(p_dir(4:6, iw), p_dir(4:6, iw)))
        if (dn > MAX_DTRANS) max_s = max(max_s, dn / MAX_DTRANS)
        if (rn > MAX_DROT)   max_s = max(max_s, rn / MAX_DROT)
    end do
    step_scl = 1.0_wp / max_s
    p_dir = step_scl * p_dir
    dg = step_scl * dg

    alpha = 1.0_wp
    accepted = .false.
    do ils = 1, MAX_LS
        do iw = 1, nw
            com_t(:, iw) = com_c(:, iw) + alpha * p_dir(1:3, iw)
            if (slv%n_rot_dof > 0) then
                call rodrigues_mat(alpha * p_dir(4:6, iw), dR)
                R_t(:, :, iw) = matmul(dR, R_c(:, :, iw))
                call reorth_rot3(R_t(:, :, iw))
            else
                R_t(:, :, iw) = R_c(:, :, iw)
            end if
        end do
        call eval_box_pbc_6dof(sol, slv, nw, com_t, R_t, boxL, rcut, nb, ess_try, evv_try, g_t, ok_g)
        e_try = ess_try + evv_try
        if (ok_g .and. e_try <= e_cur + C1_ARMIJO * alpha * dg) then
            accepted = .true.; exit
        end if
        alpha = 0.5_wp * alpha
    end do

    if (.not. accepted) then
        if (hist_cnt > 0) then
            hist_cnt = 0; hist_ptr = 0; gamma_h = 1.0_wp
            cycle
        else
            exit
        end if
    end if

    s_vec = reshape(alpha * p_dir, (/ ndof /))
    y_vec = reshape(g_t - g_c, (/ ndof /))
    sy = dot_product(s_vec, y_vec)
    yy = dot_product(y_vec, y_vec)
    if (sy > 1.0D-14 * sqrt(dot_product(s_vec, s_vec) * max(1.0D-30, yy))) then
        hist_ptr = mod(hist_ptr, M_HIST) + 1
        hist_cnt = min(hist_cnt + 1, M_HIST)
        s_hist(:, hist_ptr) = s_vec
        y_hist(:, hist_ptr) = y_vec
        rho_hist(hist_ptr) = 1.0_wp / sy
        gamma_h = sy / max(1.0D-30, yy)
    end if

    com_c = com_t; R_c = R_t; g_c = g_t
    e_cur = e_try; e_ss = ess_try; e_vv = evv_try
    grms_out = sqrt(sum(g_c * g_c) / real(ndof_eff, wp))
    niter_out = iter

    if (nblist_needs_rebuild(nw, com_c, boxL, rskin_eff, nb)) then
        call nblist_build(sol, slv, nw, com_c, boxL, rcut, rskin_eff, 1, nb)
        call eval_box_pbc_6dof(sol, slv, nw, com_c, R_c, boxL, rcut, nb, e_ss, e_vv, g_c, ok_g)
        e_cur = e_ss + e_vv
        grms_out = sqrt(sum(g_c * g_c) / real(ndof_eff, wp))
    end if
end do

e_tot = e_cur
com_io = com_c; rot_io = R_c
call wrap_coms_pbc(nw, com_io, boxL)

call nblist_free(nb)
deallocate(com_c, R_c, com_t, R_t, g_c, g_t, p_dir, q_vec)
deallocate(s_hist, y_hist, rho_hist, alpha_h, s_vec, y_vec)
end subroutine minimize_box_pbc_rigid


!!---- Optimize whole periodic boxes for all cached production MD frames in parallel
subroutine quench_cached_boxes(sol, slv, ctrl, cache, ierr)
implicit none
type(solute_param_t), intent(in) :: sol
type(solvent_model_t), intent(inout) :: slv
type(solv_ctrl_t), intent(in) :: ctrl
type(md_cache_t), intent(inout) :: cache
integer, intent(out) :: ierr

integer :: nsnap, nslv, iframe
real(wp) :: e_vv_d

ierr = 0
if (.not. cache%valid .or. cache%nsnap <= 0 .or. cache%nslv <= 0) then
    ierr = 1; return
end if

call solvent_build_pair_tables(sol, slv)
nsnap = cache%nsnap
nslv  = cache%nslv

if (allocated(cache%e_ss_box))  deallocate(cache%e_ss_box)
if (allocated(cache%e_tot_box)) deallocate(cache%e_tot_box)
if (allocated(cache%grms_box))  deallocate(cache%grms_box)
if (allocated(cache%iter_box))  deallocate(cache%iter_box)
allocate(cache%e_ss_box(nsnap), cache%e_tot_box(nsnap), cache%grms_box(nsnap), cache%iter_box(nsnap))

if (ctrl%verbose) then
    write(*, "(/,a,i0,a,i0,a,a,a)") " Optimizing whole periodic boxes for ", nsnap, &
          " MD frames (", nslv, " ", trim(slv%resname), " molecules each)..."
end if

!$OMP parallel do default(none) shared(nsnap, sol, slv, nslv, ctrl, cache) &
!$OMP private(iframe, e_vv_d) schedule(dynamic, 1) num_threads(max(1, ctrl%nthr))
do iframe = 1, nsnap
    call minimize_box_pbc_rigid(sol, slv, nslv, cache%boxL_snap(:, iframe), ctrl%rcut_ang, &
                                cache%com_snap(:, :, iframe), cache%rot_snap(:, :, :, iframe), &
                                cache%e_tot_box(iframe), cache%e_ss_box(iframe), e_vv_d, &
                                cache%grms_box(iframe), cache%iter_box(iframe))
end do
!$OMP end parallel do

cache%quenched = .true.
if (ctrl%verbose) then
    write(*, "(a,f8.2,a,f8.2,a,f5.1,a)") " Box optimization done: E_ss(box) =", &
          minval(cache%e_ss_box), " to", maxval(cache%e_ss_box), " kcal/mol (iter:", &
          real(sum(cache%iter_box), wp) / real(nsnap, wp), ")"
end if
end subroutine quench_cached_boxes


!!---- Permutation-invariant solvent COM RMSD between two clusters in shared solute frame
real(wp) function perm_inv_com_rmsd(nw, comA, comB) result(rmsd)
implicit none
integer, intent(in) :: nw
real(wp), intent(in) :: comA(3, nw), comB(3, nw)
real(wp) :: d2(nw, nw), dv(3), best_d, cur_s, swp_s, tot
integer :: perm(nw), i, j, best_j, it, tmp
logical :: used(nw), improved

if (nw <= 0) then; rmsd = 0.0_wp; return; end if
do j = 1, nw
    do i = 1, nw
        dv = comA(:, i) - comB(:, j)
        d2(i, j) = dv(1)*dv(1) + dv(2)*dv(2) + dv(3)*dv(3)
    end do
end do

used = .false.
do i = 1, nw
    best_j = 1; best_d = 1.0D30
    do j = 1, nw
        if (used(j)) cycle
        if (d2(i, j) < best_d) then
            best_d = d2(i, j); best_j = j
        end if
    end do
    perm(i) = best_j
    used(best_j) = .true.
end do

do it = 1, 20
    improved = .false.
    do i = 1, nw - 1
        do j = i + 1, nw
            cur_s = d2(i, perm(i)) + d2(j, perm(j))
            swp_s = d2(i, perm(j)) + d2(j, perm(i))
            if (swp_s + 1.0D-12 < cur_s) then
                tmp = perm(i); perm(i) = perm(j); perm(j) = tmp
                improved = .true.
            end if
        end do
    end do
    if (.not. improved) exit
end do

tot = 0.0_wp
do i = 1, nw
    tot = tot + d2(i, perm(i))
end do
rmsd = sqrt(tot / real(nw, wp))
end function perm_inv_com_rmsd


!!---- Mode 5: Extract nested series of strongest-bound clusters (Nsolv-N.xyz)
!!     from the single best optimized frame (lowest E_ss(box))
subroutine extract_nested_series_best_frame(sol, slv, ctrl, cache, best_frame, cres)
implicit none
type(solute_param_t), intent(in) :: sol
type(solvent_model_t), intent(in) :: slv
type(solv_ctrl_t), intent(in) :: ctrl
type(md_cache_t), intent(in) :: cache
integer, intent(in) :: best_frame
type(cluster_res_t), intent(out) :: cres

integer :: nslv, ns, iw, is, a, k, ic, n_beg, n_end, n_stp, n_ser, nw_max, nw_cur, iw_w
real(wp) :: boxL(3), invL(3), sh(3), sh_best(3), d(3), r2, d2_min, inv_r2, sr6, e_pair, ew_max
character(len=16) :: nstr, fn_lbl
integer, allocatable :: ord_best(:), n_list(:)
real(wp), allocatable :: dmin_arr(:), ei_raw(:), ei_rank(:), sh_best_all(:,:)
real(wp), allocatable :: r_site_tmp(:,:), r_cl_best(:,:,:), r_orig_best(:,:,:)

nslv = cache%nslv
ns   = slv%nsite
boxL = cache%boxL_snap(:, best_frame)
invL = 1.0_wp / boxL

allocate(ord_best(nslv), dmin_arr(nslv), ei_raw(nslv), ei_rank(nslv))
allocate(sh_best_all(3, nslv), r_site_tmp(3, ns))

do iw = 1, nslv
    do a = 1, ns
        r_site_tmp(:, a) = cache%com_snap(:, iw, best_frame) + &
                           matmul(cache%rot_snap(:, :, iw, best_frame), slv%body_xyz(:, a))
    end do
    d2_min = 1.0D30
    sh_best = 0.0_wp
    do is = 1, sol%nsol
        sh = -boxL * anint((cache%com_snap(:, iw, best_frame) - sol%xyz_box(:, is)) * invL)
        do a = 1, ns
            d = (r_site_tmp(:, a) + sh) - sol%xyz_box(:, is)
            r2 = d(1)*d(1) + d(2)*d(2) + d(3)*d(3)
            if (r2 < d2_min) then
                d2_min = r2
                sh_best = sh
            end if
        end do
    end do
    dmin_arr(iw) = sqrt(d2_min)
    sh_best_all(:, iw) = sh_best

    e_pair = 0.0_wp
    do is = 1, sol%nsol
        do a = 1, ns
            if ((.not. slv%sw_has_lj(is, a)) .and. (.not. slv%sw_has_q(is, a))) cycle
            d = (r_site_tmp(:, a) + sh_best) - sol%xyz_box(:, is)
            r2 = max(0.04_wp, d(1)*d(1) + d(2)*d(2) + d(3)*d(3))
            inv_r2 = 1.0_wp / r2
            if (slv%sw_has_lj(is, a)) then
                sr6 = slv%sw_sig6(is, a) * inv_r2 * inv_r2 * inv_r2
                e_pair = e_pair + slv%sw_eps4(is, a) * (sr6 * sr6 - sr6)
            end if
            if (slv%sw_has_q(is, a)) then
                e_pair = e_pair + slv%sw_qij(is, a) * sqrt(inv_r2)
            end if
        end do
    end do
    ei_raw(iw) = e_pair
    if (dmin_arr(iw) <= ctrl%rcut_ang) then
        ei_rank(iw) = e_pair
    else
        ei_rank(iw) = 1.0D10 + dmin_arr(iw)
    end if
end do

call argsort_real(nslv, ei_rank, ord_best)

n_beg = max(1, min(ctrl%nser_beg, nslv))
n_end = max(n_beg, min(ctrl%nser_end, nslv))
n_stp = max(1, ctrl%nser_step)
n_ser = (n_end - n_beg) / n_stp + 1
allocate(n_list(n_ser))
do ic = 1, n_ser
    n_list(ic) = n_beg + (ic - 1) * n_stp
end do
nw_max = n_list(n_ser)

allocate(r_cl_best(3, ns, nw_max), r_orig_best(3, ns, nw_max))
do k = 1, nw_max
    iw = ord_best(k)
    sh = sh_best_all(:, iw)
    do a = 1, ns
        r_cl_best(:, a, k) = cache%com_snap(:, iw, best_frame) + sh + &
                             matmul(cache%rot_snap(:, :, iw, best_frame), slv%body_xyz(:, a))
        r_orig_best(:, a, k) = sol%com_orig + matmul(sol%rot_pca, r_cl_best(:, a, k))
    end do
end do

cres%nsite     = ns
cres%n_raw     = cache%nsnap
cres%n_kept    = n_ser
cres%n_dup     = 0
cres%nslv_best = n_list(1)
cres%nslv_max  = nw_max
cres%ncut_min  = n_list(1)
cres%ncut_max  = nw_max
cres%ncut_avg  = nint(real(sum(n_list), wp) / real(n_ser, wp))

allocate(cres%nslv_cl(n_ser), cres%e_ss_box(n_ser), cres%e_ss_cl(n_ser), cres%e_vv_cl(n_ser))
allocate(cres%t_ps(n_ser), cres%grms_box(n_ser), cres%iter_box(n_ser))
allocate(cres%e_weak_cl(n_ser), cres%d_last_cl(n_ser))
allocate(cres%r_slv_orig(3, ns, nw_max, n_ser))
cres%r_slv_orig = 0.0_wp

do ic = 1, n_ser
    nw_cur = n_list(ic)
    cres%nslv_cl(ic)  = nw_cur
    cres%e_ss_box(ic) = cache%e_ss_box(best_frame)
    cres%t_ps(ic)     = cache%t_snap(best_frame)
    cres%grms_box(ic) = cache%grms_box(best_frame)
    cres%iter_box(ic) = cache%iter_box(best_frame)

    ew_max = -1.0D30
    iw_w   = ord_best(nw_cur)
    do k = 1, nw_cur
        iw = ord_best(k)
        if (ei_raw(iw) >= ew_max) then
            ew_max = ei_raw(iw)
            iw_w   = iw
        end if
    end do
    cres%e_weak_cl(ic) = ew_max
    cres%d_last_cl(ic) = dmin_arr(iw_w)

    call eval_cluster_0d_energy(sol, slv, nw_cur, r_cl_best(:, :, 1:nw_cur), &
                                cres%e_ss_cl(ic), cres%e_vv_cl(ic))
    cres%r_slv_orig(:, :, 1:nw_cur, ic) = r_orig_best(:, :, 1:nw_cur)
end do

if (ctrl%verbose) then
    write(*, "(/,a,f6.1,a,f9.3,a)") " Best optimized frame (t =", cache%t_snap(best_frame), &
          " ps, E_ss(box) =", cache%e_ss_box(best_frame), " kcal/mol):"
    if (ctrl%nser_end > nslv) then
        write(*, "(a,i0,a)") " Note: Requested end count clamped to box solvent count (", nslv, ")."
    end if
    write(*, "(1x,a16,a7,a11,a12,a12,a11)") &
          "File            ", "N_slv", "E_weak", "E_ss(cl)", "E_vv(cl)", "d_weak(A)"
    do ic = 1, n_ser
        write(nstr, "(i0)") cres%nslv_cl(ic)
        fn_lbl = "Nsolv-" // trim(nstr) // ".xyz"
        write(*, "(1x,a16,i7,f11.3,f12.3,f12.3,f11.2)") &
              fn_lbl, cres%nslv_cl(ic), cres%e_weak_cl(ic), &
              cres%e_ss_cl(ic), cres%e_vv_cl(ic), cres%d_last_cl(ic)
    end do
    write(*, "(a)") " Note (energies in kcal/mol):"
    write(*, "(a)") "   E_weak   : Weakest solute-solvent interaction energy in the cluster"
    write(*, "(a)") "   E_ss(cl) : Total solute-solvent interaction energy in the cluster"
    write(*, "(a)") "   E_vv(cl) : Total solvent-solvent interaction energy in the cluster"
    write(*, "(a)") "   d_weak(A): Min atom distance of that weakest solvent to the solute"
end if

deallocate(ord_best, dmin_arr, ei_raw, ei_rank, sh_best_all, r_site_tmp, n_list, r_cl_best, r_orig_best)
end subroutine extract_nested_series_best_frame


!!---- Rank optimized periodic boxes by strongest E_ss(box), extract clusters directly
!!     by minimum solvent-solute atom distance (modes 1/2), pairwise solute-solvent
!!     interaction energy E_i (modes 3/4), or nested series from best frame (mode 5).
subroutine extract_clusters_from_quenched(sol, slv, ctrl, cache, cres, ierr)
implicit none
type(solute_param_t), intent(in) :: sol
type(solvent_model_t), intent(inout) :: slv
type(solv_ctrl_t), intent(in) :: ctrl
type(md_cache_t), intent(inout) :: cache
type(cluster_res_t), intent(out) :: cres
integer, intent(out) :: ierr

integer :: nsnap, nslv, ns, iframe, iw, is, k, nw_best, nw_max, nw_cur, i, j, a, tmp_i
integer :: n_kept, n_dup, best_frame, n_hit, n_zero_hit, hit_min, hit_max, hit_sum
real(wp) :: boxL(3), invL(3), sh(3), sh_best(3), d(3), r2, d2_min, rmsd_v
real(wp) :: inv_r2, sr6, e_pair, e_min_all, ei_first, ei_last
logical :: is_dup, use_energy
character(len=16) :: dstr
integer, allocatable :: cut_cnt(:), nw_tgt(:), ord_w(:,:), ord_e(:), kept_idx(:)
real(wp), allocatable :: dmin_arr(:), sh_all(:,:,:), r_site_tmp(:,:), com_cl(:,:,:), r_cl(:,:,:,:)
real(wp), allocatable :: ei_arr(:), ei_all(:,:)

call cluster_res_free(cres)
ierr = 0
if (.not. cache%valid .or. cache%nsnap <= 0 .or. cache%nslv <= 0) then
    ierr = 1; return
end if

call solvent_build_pair_tables(sol, slv)
if (.not. cache%quenched) then
    call quench_cached_boxes(sol, slv, ctrl, cache, ierr)
    if (ierr /= 0) return
end if

nsnap = cache%nsnap
nslv  = cache%nslv
ns    = slv%nsite

allocate(ord_e(nsnap))
call argsort_real(nsnap, cache%e_ss_box, ord_e)
best_frame = ord_e(1)

if (ctrl%iext_mode == 5) then
    call extract_nested_series_best_frame(sol, slv, ctrl, cache, best_frame, cres)
    deallocate(ord_e)
    return
end if

use_energy = (ctrl%iext_mode == 3 .or. ctrl%iext_mode == 4)

allocate(cut_cnt(nsnap), nw_tgt(nsnap), ord_w(nslv, nsnap))
allocate(dmin_arr(nslv), sh_all(3, nslv, nsnap), r_site_tmp(3, ns))
if (use_energy) allocate(ei_arr(nslv), ei_all(nslv, nsnap))

n_zero_hit = 0
hit_min    = nslv
hit_max    = 0
hit_sum    = 0
e_min_all  = 1.0D30

! Step 1: Compute exact minimum solvent-solute distance (and pairwise E_i for modes 3/4)
do iframe = 1, nsnap
    boxL = cache%boxL_snap(:, iframe)
    invL = 1.0_wp / boxL

    do iw = 1, nslv
        do a = 1, ns
            r_site_tmp(:, a) = cache%com_snap(:, iw, iframe) + &
                               matmul(cache%rot_snap(:, :, iw, iframe), slv%body_xyz(:, a))
        end do
        d2_min = 1.0D30
        sh_best = 0.0_wp
        do is = 1, sol%nsol
            sh = -boxL * anint((cache%com_snap(:, iw, iframe) - sol%xyz_box(:, is)) * invL)
            do a = 1, ns
                d = (r_site_tmp(:, a) + sh) - sol%xyz_box(:, is)
                r2 = d(1)*d(1) + d(2)*d(2) + d(3)*d(3)
                if (r2 < d2_min) then
                    d2_min = r2
                    sh_best = sh
                end if
            end do
        end do
        dmin_arr(iw) = sqrt(d2_min)
        sh_all(:, iw, iframe) = sh_best

        if (use_energy) then
            ! Guard molecules outside MD cutoff so long-range tails never outrank local shells
            if (dmin_arr(iw) > ctrl%rcut_ang) then
                ei_arr(iw) = 1.0D10 + dmin_arr(iw)
            else
                e_pair = 0.0_wp
                do is = 1, sol%nsol
                    do a = 1, ns
                        if ((.not. slv%sw_has_lj(is, a)) .and. (.not. slv%sw_has_q(is, a))) cycle
                        d = (r_site_tmp(:, a) + sh_best) - sol%xyz_box(:, is)
                        r2 = max(0.04_wp, d(1)*d(1) + d(2)*d(2) + d(3)*d(3))
                        inv_r2 = 1.0_wp / r2
                        if (slv%sw_has_lj(is, a)) then
                            sr6 = slv%sw_sig6(is, a) * inv_r2 * inv_r2 * inv_r2
                            e_pair = e_pair + slv%sw_eps4(is, a) * (sr6 * sr6 - sr6)
                        end if
                        if (slv%sw_has_q(is, a)) then
                            e_pair = e_pair + slv%sw_qij(is, a) * sqrt(inv_r2)
                        end if
                    end do
                end do
                ei_arr(iw) = e_pair
                if (e_pair < e_min_all) e_min_all = e_pair
            end if
        end if
    end do

    if (use_energy) then
        ei_all(:, iframe) = ei_arr
        n_hit = count(ei_arr <= -ctrl%ecut_kcal)
        if (n_hit == 0) n_zero_hit = n_zero_hit + 1
        if (n_hit < hit_min) hit_min = n_hit
        if (n_hit > hit_max) hit_max = n_hit
        hit_sum = hit_sum + n_hit
        cut_cnt(iframe) = max(1, min(n_hit, nslv))
        call argsort_real(nslv, ei_arr, ord_w(:, iframe))
    else
        cut_cnt(iframe) = max(1, min(count(dmin_arr <= ctrl%dist_cut_ang), nslv))
        call argsort_real(nslv, dmin_arr, ord_w(:, iframe))
    end if
end do

! Step 2: Use ranked frame order (ord_e already sorted ascending by E_ss(box))
allocate(kept_idx(nsnap))

cres%nsite = ns
if (ctrl%iext_mode == 3) then
    cres%ncut_min = hit_min
    cres%ncut_max = hit_max
    cres%ncut_avg = nint(real(hit_sum, wp) / real(nsnap, wp))
else
    cres%ncut_min = minval(cut_cnt)
    cres%ncut_max = maxval(cut_cnt)
    cres%ncut_avg = max(1, nint(real(sum(cut_cnt), wp) / real(nsnap, wp)))
end if
cres%n_raw = nsnap

if (ctrl%iext_mode == 2 .or. ctrl%iext_mode == 4) then
    nw_best = max(1, min(ctrl%nslv_fixed, nslv))
    nw_tgt = nw_best
else
    nw_best = cut_cnt(best_frame)
    if (ctrl%iout_mode == 1) then
        nw_tgt = cut_cnt
    else
        nw_tgt = nw_best
    end if
end if
nw_max = maxval(nw_tgt)
cres%nslv_best = nw_best

if (ctrl%verbose) then
    if (ctrl%iext_mode == 2) then
        write(*, "(/,a,i0,a)") " Extracting ", nw_best, &
              " closest solvent molecule(s) to solute per optimized box"
    else if (ctrl%iext_mode == 4) then
        write(*, "(/,a,i0,a)") " Extracting ", nw_best, &
              " solvent molecule(s) with strongest solute-solvent interaction"
    else if (ctrl%iext_mode == 3) then
        write(dstr, "(f7.2)") ctrl%ecut_kcal
        if (ctrl%iout_mode == 1) then
            write(*, "(/,a,a,a,i0,a,i0,a)") " Solvents with E_i <= -", trim(adjustl(dstr)), &
                  " kcal/mol: ", cres%ncut_min, "-", cres%ncut_max, " (exact count per file)"
        else
            write(*, "(/,a,a,a,i0,a,i0,a,i0)") " Solvents with E_i <= -", trim(adjustl(dstr)), &
                  " kcal/mol: ", cres%ncut_min, "-", cres%ncut_max, &
                  " -> best cluster N_slv = ", nw_best
        end if
        if (n_zero_hit > 0 .and. e_min_all < 1.0D9) then
            write(*, "(a,i0,a,i0,a,f8.2,a)") " Note: ", n_zero_hit, "/", nsnap, &
                  " frame(s) had 0 hits (min E_i =", e_min_all, " kcal/mol); kept 1"
        end if
    else
        write(dstr, "(f6.2)") ctrl%dist_cut_ang
        if (ctrl%iout_mode == 1) then
            write(*, "(/,a,a,a,i0,a,i0,a)") " Solvents within ", trim(adjustl(dstr)), &
                  " A of solute: ", cres%ncut_min, "-", cres%ncut_max, " (exact count per file)"
        else
            write(*, "(/,a,a,a,i0,a,i0,a,i0)") " Solvents within ", trim(adjustl(dstr)), &
                  " A of solute: ", cres%ncut_min, "-", cres%ncut_max, &
                  " -> best cluster N_slv = ", nw_best
        end if
    end if
    if (use_energy) then
        ei_first = ei_all(ord_w(1, best_frame), best_frame)
        ei_last  = ei_all(ord_w(nw_best, best_frame), best_frame)
        if (ei_last < 1.0D9) then
            if (nw_best == 1) then
                write(*, "(a,f8.2,a)") " Pairwise E_i in #1 cluster:", ei_first, " kcal/mol"
            else
                write(*, "(a,f8.2,a,f8.2,a)") " Pairwise E_i in #1 cluster:", ei_first, &
                      " to", ei_last, " kcal/mol"
            end if
        else
            write(*, "(a)") " Note: N_slv exceeds molecules within r_cut; extras added by distance."
        end if
    end if
end if

! Step 3: Unwrap selected solvent molecules cleanly around solute (closest-to-farthest)
allocate(com_cl(3, nw_max, nsnap), r_cl(3, ns, nw_max, nsnap))
com_cl = 0.0_wp; r_cl = 0.0_wp
do iframe = 1, nsnap
    nw_cur = nw_tgt(iframe)
    do k = 1, nw_cur
        iw = ord_w(k, iframe)
        sh = sh_all(:, iw, iframe)
        com_cl(:, k, iframe) = cache%com_snap(:, iw, iframe) + sh
        do a = 1, ns
            r_cl(:, a, k, iframe) = com_cl(:, k, iframe) + &
                                    matmul(cache%rot_snap(:, :, iw, iframe), slv%body_xyz(:, a))
        end do
    end do
end do

! Step 4: Deduplicate in ranked E_ss(box) order up to ctrl%nexport clusters
n_kept = 0; n_dup = 0
do i = 1, nsnap
    iframe = ord_e(i)
    nw_cur = nw_tgt(iframe)
    is_dup = .false.
    do j = 1, n_kept
        tmp_i = kept_idx(j)
        if (nw_cur == nw_tgt(tmp_i) .and. abs(cache%e_ss_box(iframe) - cache%e_ss_box(tmp_i)) < ctrl%dedup_de) then
            rmsd_v = perm_inv_com_rmsd(nw_cur, com_cl(:, 1:nw_cur, iframe), com_cl(:, 1:nw_cur, tmp_i))
            if (rmsd_v < ctrl%dedup_rmsd) then
                is_dup = .true.; exit
            end if
        end if
    end do
    if (is_dup) then
        n_dup = n_dup + 1
    else
        n_kept = n_kept + 1
        kept_idx(n_kept) = iframe
        if (n_kept >= ctrl%nexport) exit
    end if
end do

cres%n_kept = n_kept
cres%n_dup  = n_dup
allocate(cres%nslv_cl(n_kept), cres%e_ss_box(n_kept), cres%e_ss_cl(n_kept), cres%e_vv_cl(n_kept))
allocate(cres%t_ps(n_kept), cres%grms_box(n_kept), cres%iter_box(n_kept))
do i = 1, n_kept
    cres%nslv_cl(i) = nw_tgt(kept_idx(i))
end do
cres%nslv_max = maxval(cres%nslv_cl)
allocate(cres%r_slv_orig(3, ns, cres%nslv_max, n_kept))
cres%r_slv_orig = 0.0_wp

! Step 5: Compute diagnostic 0D cluster energies and map back to exact original solute frame
do i = 1, n_kept
    iframe = kept_idx(i)
    nw_cur = cres%nslv_cl(i)
    cres%e_ss_box(i) = cache%e_ss_box(iframe)
    cres%t_ps(i)     = cache%t_snap(iframe)
    cres%grms_box(i) = cache%grms_box(iframe)
    cres%iter_box(i) = cache%iter_box(iframe)
    call eval_cluster_0d_energy(sol, slv, nw_cur, r_cl(:, :, 1:nw_cur, iframe), &
                                cres%e_ss_cl(i), cres%e_vv_cl(i))

    do k = 1, nw_cur
        do a = 1, ns
            cres%r_slv_orig(:, a, k, i) = sol%com_orig + matmul(sol%rot_pca, r_cl(:, a, k, iframe))
        end do
    end do
end do

if (ctrl%verbose) then
    write(*, "(/,a,i0,a,i0,a)") " Top ", n_kept, " best-solvated clusters ranked by E_ss(box) (", &
          n_dup, " duplicate(s) filtered):"
    write(*, "(a6,a7,a12,a12,a12,a10,a6,a8)") &
          "Rank", "N_slv", "E_ss(box)", "E_ss(cl)", "E_vv(cl)", "Time(ps)", "Iter", "Grms"
    do i = 1, n_kept
        write(*, "(i6,i7,f12.3,f12.3,f12.3,f10.1,i6,f8.3)") &
              i, cres%nslv_cl(i), cres%e_ss_box(i), cres%e_ss_cl(i), cres%e_vv_cl(i), &
              cres%t_ps(i), cres%iter_box(i), cres%grms_box(i)
    end do
    write(*, "(a)") " Note (energies in kcal/mol):"
    write(*, "(a)") "   E_ss(box): Solute-solvent interaction energy in the full periodic box"
    write(*, "(a)") "   E_ss(cl) : Solute-solvent interaction energy in the extracted cluster"
    write(*, "(a)") "   E_vv(cl) : Solvent-solvent interaction energy in the extracted cluster"
end if

if (allocated(ei_arr)) deallocate(ei_arr, ei_all)
deallocate(cut_cnt, nw_tgt, ord_w, dmin_arr, sh_all, r_site_tmp, com_cl, r_cl, ord_e, kept_idx)
end subroutine extract_clusters_from_quenched


subroutine argsort_real(n, vals, idx)
implicit none
integer, intent(in) :: n
real(wp), intent(in) :: vals(n)
integer, intent(out) :: idx(n)
integer :: i, j, key
do i = 1, n; idx(i) = i; end do
block
    integer, parameter :: GAPS(8) = (/ 701, 301, 132, 57, 23, 10, 4, 1 /)
    integer :: ig, gap
    do ig = 1, 8
        gap = GAPS(ig)
        if (gap >= n) cycle
        do i = gap + 1, n
            key = idx(i)
            j = i
            do while (j > gap)
                if (vals(idx(j - gap)) <= vals(key)) exit
                idx(j) = idx(j - gap)
                j = j - gap
            end do
            idx(j) = key
        end do
    end do
end block
end subroutine argsort_real


!!==============================================================================
!! Section 6: File Writers (traj.xyz, cluster_i.xyz, md.pdb, box .pdb/.xyz)
!!==============================================================================

subroutine write_one_cluster_frame(iu, ic, sol, slv, cres)
implicit none
integer, intent(in) :: iu, ic
type(solute_param_t), intent(in) :: sol
type(solvent_model_t), intent(in) :: slv
type(cluster_res_t), intent(in) :: cres
integer :: is, iw, a, nw_cur, natm_tot

nw_cur = cres%nslv_cl(ic)
natm_tot = sol%nsol + slv%nsite * nw_cur
write(iu, "(i8)") natm_tot
write(iu, "(a,i3,a,f10.3,a,f10.3,a,f10.3,a,f6.1,a,i4)") &
      "Cluster #", ic, "  E_ss(box)=", cres%e_ss_box(ic), " kcal/mol  E_ss(cl)=", cres%e_ss_cl(ic), &
      "  E_vv(cl)=", cres%e_vv_cl(ic), "  t=", cres%t_ps(ic), " ps  N_slv=", nw_cur
do is = 1, sol%nsol
    write(iu, "(a2,3f14.6)") md_elem_sym(sol%eleidx(is)), &
          sol%xyz_orig(1, is), sol%xyz_orig(2, is), sol%xyz_orig(3, is)
end do
do iw = 1, nw_cur
    do a = 1, slv%nsite
        write(iu, "(a2,3f14.6)") md_elem_sym(slv%eleidx(a)), cres%r_slv_orig(:, a, iw, ic)
    end do
end do
end subroutine write_one_cluster_frame


subroutine write_clusters_xyz(fname, sol, slv, cres, ierr)
implicit none
character(len=*), intent(in) :: fname
type(solute_param_t), intent(in) :: sol
type(solvent_model_t), intent(in) :: slv
type(cluster_res_t), intent(in) :: cres
integer, intent(out) :: ierr
integer :: iu, ios, ic

ierr = 0
if (cres%n_kept <= 0) then; ierr = 1; return; end if
open(newunit=iu, file=trim(fname), status="replace", action="write", iostat=ios)
if (ios /= 0) then; ierr = 2; return; end if
do ic = 1, cres%n_kept
    call write_one_cluster_frame(iu, ic, sol, slv, cres)
end do
close(iu)
end subroutine write_clusters_xyz


subroutine write_clusters_separate(prefix, sol, slv, cres, ierr)
implicit none
character(len=*), intent(in) :: prefix
type(solute_param_t), intent(in) :: sol
type(solvent_model_t), intent(in) :: slv
type(cluster_res_t), intent(in) :: cres
integer, intent(out) :: ierr
integer :: iu, ios, ic
character(len=16) :: idx_str
character(len=300) :: fn

ierr = 0
if (cres%n_kept <= 0) then; ierr = 1; return; end if
do ic = 1, cres%n_kept
    write(idx_str, "(i0)") ic
    fn = trim(prefix) // trim(idx_str) // ".xyz"
    open(newunit=iu, file=trim(fn), status="replace", action="write", iostat=ios)
    if (ios /= 0) then; ierr = 2; return; end if
    call write_one_cluster_frame(iu, ic, sol, slv, cres)
    close(iu)
end do
end subroutine write_clusters_separate


subroutine write_clusters_nsolv(sol, slv, cres, ierr)
implicit none
type(solute_param_t), intent(in) :: sol
type(solvent_model_t), intent(in) :: slv
type(cluster_res_t), intent(in) :: cres
integer, intent(out) :: ierr
integer :: iu, ios, ic, is, iw, a, nw_cur
character(len=16) :: nstr
character(len=64) :: fn

ierr = 0
if (cres%n_kept <= 0) then; ierr = 1; return; end if
do ic = 1, cres%n_kept
    nw_cur = cres%nslv_cl(ic)
    write(nstr, "(i0)") nw_cur
    fn = "Nsolv-" // trim(nstr) // ".xyz"
    open(newunit=iu, file=trim(fn), status="replace", action="write", iostat=ios)
    if (ios /= 0) then; ierr = 2; return; end if
    write(iu, "(i8)") sol%nsol + slv%nsite * nw_cur
    write(iu, "(a,i0,a,f9.3,a,f10.3,a,f10.3,a,f10.3,a,f6.1,a)") &
          "Nsolv=", nw_cur, "  E_weak=", cres%e_weak_cl(ic), &
          "  E_ss(cl)=", cres%e_ss_cl(ic), "  E_vv(cl)=", cres%e_vv_cl(ic), &
          "  E_ss(box)=", cres%e_ss_box(ic), " kcal/mol  t=", cres%t_ps(ic), " ps"
    do is = 1, sol%nsol
        write(iu, "(a2,3f14.6)") md_elem_sym(sol%eleidx(is)), &
              sol%xyz_orig(1, is), sol%xyz_orig(2, is), sol%xyz_orig(3, is)
    end do
    do iw = 1, nw_cur
        do a = 1, slv%nsite
            write(iu, "(a2,3f14.6)") md_elem_sym(slv%eleidx(a)), cres%r_slv_orig(:, a, iw, ic)
        end do
    end do
    close(iu)
end do
end subroutine write_clusters_nsolv


subroutine write_clusters_output(ctrl, sol, slv, cres, ierr)
implicit none
type(solv_ctrl_t), intent(in) :: ctrl
type(solute_param_t), intent(in) :: sol
type(solvent_model_t), intent(in) :: slv
type(cluster_res_t), intent(in) :: cres
integer, intent(out) :: ierr
if (ctrl%iext_mode == 5) then
    call write_clusters_nsolv(sol, slv, cres, ierr)
else if (ctrl%iout_mode == 1) then
    call write_clusters_separate(ctrl%out_prefix, sol, slv, cres, ierr)
else
    call write_clusters_xyz(ctrl%out_file, sol, slv, cres, ierr)
end if
end subroutine write_clusters_output


subroutine write_box_xyz(fname, sol, slv, cache, ierr)
implicit none
character(len=*), intent(in) :: fname
type(solute_param_t), intent(in) :: sol
type(solvent_model_t), intent(in) :: slv
type(md_cache_t), intent(in) :: cache
integer, intent(out) :: ierr
integer :: iu, ios, is, iw, a
real(wp) :: xyz(3)

ierr = 0
if (.not. cache%valid) then; ierr = 1; return; end if
open(newunit=iu, file=trim(fname), status="replace", action="write", iostat=ios)
if (ios /= 0) then; ierr = 2; return; end if
write(iu, "(i8)") sol%nsol + slv%nsite * cache%nslv
write(iu, "(a,f8.2,a,f12.3,a,3f8.3)") "t=", cache%t_snap(cache%nsnap), &
      " ps  E_pot=", cache%avg_epot, " kcal/mol  Box=", &
      cache%boxL_fin(1), cache%boxL_fin(2), cache%boxL_fin(3)
do is = 1, sol%nsol
    write(iu, "(a2,3f14.6)") md_elem_sym(sol%eleidx(is)), sol%xyz_box(:, is)
end do
do iw = 1, cache%nslv
    do a = 1, slv%nsite
        xyz = cache%com_fin(:, iw) + matmul(cache%rot_fin(:, :, iw), slv%body_xyz(:, a))
        write(iu, "(a2,3f14.6)") md_elem_sym(slv%eleidx(a)), xyz
    end do
end do
close(iu)
end subroutine write_box_xyz


subroutine write_md_frame_pdb(iu, iframe, sol, slv, nslv, com_s, rot_s, boxL, t_ps, e_pot, multi_model)
implicit none
integer, intent(in) :: iu, iframe, nslv
type(solute_param_t), intent(in) :: sol
type(solvent_model_t), intent(in) :: slv
real(wp), intent(in) :: com_s(3, nslv), rot_s(3, 3, nslv), boxL(3), t_ps, e_pot
logical, intent(in) :: multi_model
integer :: is, iw, a, serial, resno
real(wp) :: shift(3), invL(3), com_w(3), xyz(3)
character(len=2) :: sym
character(len=4) :: aname
character(len=1) :: chn_slv

shift = 0.5_wp * boxL
invL  = 1.0_wp / boxL
if (slv%resname == "WAT") then; chn_slv = "W"
else; chn_slv = "S"; end if

if (multi_model) then
    write(iu, "(a,i5,a,f8.2,a,f11.2,a)") "REMARK Frame ", iframe, "  t=", t_ps, &
          " ps  E_pot=", e_pot, " kcal/mol"
else
    write(iu, "(a,a,a)") "REMARK Generated by Multiwfn Microsolvation MD (", trim(slv%name), ")"
end if
write(iu, "('CRYST1',3f9.3,3f7.2,' P 1           1')") &
      boxL(1), boxL(2), boxL(3), 90.0_wp, 90.0_wp, 90.0_wp
if (multi_model) write(iu, "('MODEL ',i8)") iframe

serial = 0
do is = 1, sol%nsol
    serial = serial + 1
    sym = adjustr(md_elem_sym(sol%eleidx(is)))
    if (len_trim(adjustl(sym)) == 1) then
        aname = " " // trim(adjustl(sym)) // "  "
    else
        aname = trim(adjustl(sym)) // "  "
    end if
    xyz = sol%xyz_box(:, is) + shift
    write(iu, "('HETATM',i5,1x,a4,1x,'SOL',1x,'A',i4,4x,3f8.3,2f6.2,10x,a2)") &
          mod(serial - 1, 99999) + 1, aname, 1, xyz(1), xyz(2), xyz(3), 1.0_wp, 0.0_wp, sym
end do

do iw = 1, nslv
    resno = mod(iw - 1, 9998) + 2
    com_w = com_s(:, iw) - boxL * anint(com_s(:, iw) * invL) + shift
    do a = 1, slv%nsite
        serial = serial + 1
        sym = adjustr(md_elem_sym(slv%eleidx(a)))
        xyz = com_w + matmul(rot_s(:, :, iw), slv%body_xyz(:, a))
        write(iu, "('ATOM  ',i5,1x,a4,1x,a3,1x,a1,i4,4x,3f8.3,2f6.2,10x,a2)") &
              mod(serial - 1, 99999) + 1, slv%pdb_aname(a), slv%resname, chn_slv, resno, &
              xyz(1), xyz(2), xyz(3), 1.0_wp, 0.0_wp, sym
    end do
end do

if (multi_model) then
    write(iu, "(a)") "ENDMDL"
else
    write(iu, "(a)") "END"
end if
end subroutine write_md_frame_pdb


subroutine write_box_pdb(fname, sol, slv, cache, ierr)
implicit none
character(len=*), intent(in) :: fname
type(solute_param_t), intent(in) :: sol
type(solvent_model_t), intent(in) :: slv
type(md_cache_t), intent(in) :: cache
integer, intent(out) :: ierr
integer :: iu, ios

ierr = 0
if (.not. cache%valid) then; ierr = 1; return; end if
open(newunit=iu, file=trim(fname), status="replace", action="write", iostat=ios)
if (ios /= 0) then; ierr = 2; return; end if
call write_md_frame_pdb(iu, 1, sol, slv, cache%nslv, cache%com_fin, cache%rot_fin, &
                        cache%boxL_fin, cache%t_snap(cache%nsnap), cache%avg_epot, .false.)
close(iu)
end subroutine write_box_pdb


subroutine print_solute_params(sol)
implicit none
type(solute_param_t), intent(in) :: sol
integer :: i
real(wp) :: qsum
qsum = sum(sol%q_atm)
if (abs(qsum) < 1.0D-10) qsum = 0.0_wp
write(*, "(/,a)") " ----------- Solute Nonbonded Parameters (GAFF2 + UFF fallback) ------------"
write(*, "(a,a)") " Parameter file : ", trim(sol%dat_path)
write(*, "(a,i0,a,i0,a)") " LJ assignment  : ", sol%n_gaff2, " atom(s) from GAFF2, ", &
      sol%n_uff, " atom(s) from UFF fallback"
write(*, "(a,a)") " Charge source  : ", trim(sol%chg_label)
write(*, "(a,f10.6,a)") " Total charge   : ", qsum, " e"
write(*, "(a)") "  Atom  Elem  Type  Source     R* (A)   eps (kcal/mol)     Charge (e)"
do i = 1, sol%nsol
    write(*, "(i6,3x,a2,4x,a2,3x,a5,2x,f9.4,3x,f12.6,4x,f12.6)") &
          i, md_elem_sym(sol%eleidx(i)), sol%atype(i), sol%lj_src(i), &
          sol%vdw_rstar(i), sol%vdw_eps(i), sol%q_atm(i)
end do
write(*, "(a)") " ---------------------------------------------------------------------------"
end subroutine print_solute_params


subroutine print_solvent_params(slv)
implicit none
type(solvent_model_t), intent(in) :: slv
integer :: i
real(wp) :: qsum
character(len=16) :: eps_str
qsum = sum(slv%q_site)
if (abs(qsum) < 1.0D-10) qsum = 0.0_wp
if (slv%eps_rf <= 0.0_wp .or. slv%eps_rf > 1.0D6) then
    eps_str = "inf (conducting)"
else
    write(eps_str, "(f8.2)") slv%eps_rf
    eps_str = adjustl(eps_str)
end if
write(*, "(/,a)") " ---------------------- Solvent Nonbonded Parameters -----------------------"
write(*, "(a,a,a,a,a)") " Solvent model  : ", trim(slv%name), "  [PDB res: ", slv%resname, "]"
write(*, "(a,a)")       " Charge source  : ", trim(slv%chg_label)
write(*, "(a,f8.3,a,i0,a,f5.2,a)") " Mass / DOF / R : ", slv%mol_mass, " amu | ", &
      slv%n_dof, " DOF | R_mol = ", slv%rmol, " A"
write(*, "(a,a,a,f6.3,a,f10.6,a)") " RF eps / rho0  : ", trim(eps_str), " | ", &
      slv%rho_init, " g/cm3 | q_sum =", qsum, " e"
write(*, "(a)") "  Site  Elem  Type  Source     R* (A)   eps (kcal/mol)     Charge (e)"
do i = 1, slv%nsite
    write(*, "(i6,3x,a2,4x,a2,3x,a5,2x,f9.4,3x,f12.6,4x,f12.6)") &
          i, md_elem_sym(slv%eleidx(i)), slv%atype(i), slv%lj_src(i), &
          slv%vdw_rstar(i), slv%vdw_eps(i), slv%q_site(i)
end do
write(*, "(a)") " ---------------------------------------------------------------------------"
end subroutine print_solvent_params

end module md_solvater_mod


!!==============================================================================
!! Interactive Multiwfn Interface: Subfunction 13 of Main Function 300
!!==============================================================================

subroutine solvater_main
use defvar
use util
use forcefield_mod
use md_solvater_mod
implicit none

type(solv_ctrl_t) :: ctrl
type(solute_param_t) :: sol
type(solvent_model_t) :: slv
type(md_cache_t) :: cache
type(cluster_res_t) :: cres
integer :: isel, isel2, i, ierr, ios, itime1, itime2, conn_dim, n1_in, n2_in, n3_in
logical :: has_mol_conn, has_loaded_chg, sol_ready, slv_ready
real(wp) :: tmpchg, t1_in, t2_in
integer(2) :: dummy_conn(1, 1)
integer, allocatable :: eleidx(:)
real(wp), allocatable :: xyz_bohr(:,:), q_loaded(:)
character(len=260) :: c260tmp
character(len=48) :: chg_str, ext_str, slv_str
character(len=16) :: num_str

if (ncenter <= 0) then
    write(*, *) "Error: No atomic coordinates are currently loaded!"
    return
end if
if (ifPBC > 0) then
    write(*, "(/,a)") " Error: This function solvates an isolated (non-periodic) solute molecule."
    write(*, "(a)")   "        Periodic boundary condition systems are not supported as input solute."
    return
end if
if (any(a(1:ncenter)%index < 1 .or. a(1:ncenter)%index > 103)) then
    write(*, "(/,a)") " Error: Input contains ghost atoms or unsupported elements (supported Z = 1..103)."
    return
end if

allocate(eleidx(ncenter), xyz_bohr(3, ncenter), q_loaded(ncenter))
do i = 1, ncenter
    eleidx(i) = a(i)%index
    xyz_bohr(1, i) = a(i)%x
    xyz_bohr(2, i) = a(i)%y
    xyz_bohr(3, i) = a(i)%z
    q_loaded(i) = a(i)%charge
end do

has_loaded_chg = (ifiletype == 4)
has_mol_conn = .false.
if (allocated(connmat) .and. (ifiletype == 11 .or. ifiletype == 13)) then
    if (size(connmat, 1) >= ncenter .and. size(connmat, 2) >= ncenter) then
        has_mol_conn = any(connmat(1:ncenter, 1:ncenter) > 0_2)
    end if
end if
dummy_conn = 0_2

ctrl = solv_ctrl_t()
ctrl%nthr = max(1, nthreads)
if (has_loaded_chg) then
    ctrl%chgnet_int = nint(sum(q_loaded))
else if (loadcharge /= -99) then
    ctrl%chgnet_int = loadcharge
else if (nelec > 0.0_wp) then
    tmpchg = sum(a(1:ncenter)%charge) - nelec
    ctrl%chgnet_int = nint(tmpchg)
else
    ctrl%chgnet_int = 0
end if

sol_ready = .false.
slv_ready = .false.

if (has_loaded_chg) then
    write(*, "(/,a,f10.5)") " Note: Atomic charges loaded from .chg/.pqr file will be used directly (sum =", &
          sum(q_loaded), ")."
end if

solvmenu: do while (.true.)
    if (ctrl%isolv_id >= 1 .and. ctrl%isolv_id <= N_BUILTIN_SOLVENTS) then
        slv_str = trim(builtin_solvent_name(ctrl%isolv_id))
    else
        slv_str = "Custom (" // trim(ctrl%custom_slv_file) // ")"
    end if

    select case (ctrl%ichg_mode)
    case (1)
        if (has_loaded_chg) then
            chg_str = "Auto (loaded .chg/.pqr)"
        else
            chg_str = "Auto (ABCG2 -> EEQBC fallback)"
        end if
    case (2); chg_str = "ABCG2"
    case (3); chg_str = "EEQBC (Z=1..103)"
    case (4); chg_str = "QEq (Z=1..103)"
    case (5); chg_str = "External file (" // trim(ctrl%ext_chg_file) // ")"
    case default; chg_str = "Auto"
    end select

    select case (ctrl%iext_mode)
    case (1)
        write(num_str, "(f6.2)") ctrl%dist_cut_ang
        ext_str = "Solvent-solute dist <= " // trim(adjustl(num_str)) // " A"
    case (2)
        write(ext_str, "(a,i0,a)") "Closest ", ctrl%nslv_fixed, " solvent molecules"
    case (3)
        write(num_str, "(f7.2)") ctrl%ecut_kcal
        ext_str = "Sol-slv E_i <= -" // trim(adjustl(num_str)) // " kcal/mol"
    case (4)
        write(ext_str, "(a,i0,a)") "Top ", ctrl%nslv_fixed, " strongest-bound solvents"
    case (5)
        write(ext_str, "(a,i0,a,i0,a,i0,a)") "Series Nsolv=", ctrl%nser_beg, &
              ",", ctrl%nser_end, ",", ctrl%nser_step, " (best frame)"
    case default
        ext_str = "Solvent-solute dist <= 5.00 A"
    end select

    write(*, *)
    call menutitle("Generate microsolvation clusters by molecular dynamics", 6, 1)
    write(*, "(a)") " -1 Select solvent, current: " // trim(slv_str)
    write(*, *) " 0 Return"
    write(*, *) " 1 Start NPT MD simulation and generate microsolvation clusters"
    if (cache%valid) then
        write(*, "(a,i0,a)") "  2 Re-extract clusters from cached ", cache%nsnap, " optimized MD frames"
        write(*, *) " 3 Export final equilibrated solvated box (.pdb / .xyz)"
    end if
    write(*, "(a)") "  4 Select solute atomic charge source, current: " // trim(chg_str)
    write(*, "(a,i0)") "  5 Set integer net charge of solute, current: ", ctrl%chgnet_int
    write(*, "(a)") "  6 Select cluster extraction mode, current: " // trim(ext_str)
    write(*, "(a,f6.1,a,f5.1,a)") "  7 Set MD total & equilibration time, current:", &
          ctrl%t_total_ps, " ps (eq:", ctrl%t_eq_ps, " ps)"
    write(*, "(a,f6.2,a,f5.2,a)") "  8 Set temperature and pressure, current: ", &
          ctrl%temp_k, " K, ", ctrl%press_atm, " atm"
    write(*, "(a,f5.2,a)") "  9 Set solvent box padding around solute, current: ", ctrl%pad_ang, " A"
    write(*, "(a,i0,a,i0)") " 10 Set sampled MD frames & exported clusters, current: ", &
          ctrl%nsample, " -> top ", ctrl%nexport
    if (ctrl%iext_mode /= 5) then
        if (ctrl%iout_mode == 1) then
            write(*, "(a)") " 11 Select cluster export mode, current: Separate (" // &
                  trim(ctrl%out_prefix) // "1.xyz, ...)"
        else
            write(*, "(a)") " 11 Select cluster export mode, current: Single trajectory (" // &
                  trim(ctrl%out_file) // ")"
        end if
    end if
    if (ctrl%save_md_traj) then
        write(*, "(a)") " 12 Toggle saving full MD box trajectory, current: Yes (" // trim(ctrl%md_traj_file) // ")"
    else
        write(*, *) "12 Toggle saving full MD box trajectory, current: No"
    end if
    write(*, *) "13 Print solute and solvent nonbonded parameters and atomic charges"
    if (ctrl%rng_seed == 0) then
        write(*, *) "14 Set random number seed, current: Clock-based (random)"
    else
        write(*, "(a,i0)") " 14 Set random number seed, current: ", ctrl%rng_seed
    end if

    read(*, *) isel

    if (isel == 0) then
        exit solvmenu

    else if (isel == -1) then
        write(*, *)
        write(*, "(a)") " Select rigid solvent for microsolvation:"
        write(*, "(a)") "   1 Water (OPC3) [Default]              8 Tetrahydrofuran (THF)"
        write(*, "(a)") "   2 Methanol (MeOH)                     9 Dichloromethane (DCM)"
        write(*, "(a)") "   3 Ethanol (EtOH)                     10 Chloroform (CHCl3)"
        write(*, "(a)") "   4 Acetonitrile (MeCN)                11 Carbon tetrachloride (CCl4)"
        write(*, "(a)") "   5 Dimethyl sulfoxide (DMSO)          12 Benzene"
        write(*, "(a)") "   6 Acetone                            13 Toluene"
        write(*, "(a)") "   7 N,N-Dimethylformamide (DMF)        14 Custom solvent file"
        read(*, *) isel2
        if (isel2 >= 1 .and. isel2 <= N_BUILTIN_SOLVENTS) then
            ctrl%isolv_id = isel2
            if (isel2 == 1) then
                ctrl%rcut_ang = 9.0_wp
            else
                ctrl%rcut_ang = 10.0_wp
            end if
            slv_ready = .false.; call md_cache_free(cache)
        else if (isel2 == N_BUILTIN_SOLVENTS + 1) then
            write(*, "(a)") " Input path to custom solvent file (.xyz, .mol2, .chg, or .pqr):"
            read(*, "(a)") c260tmp
            c260tmp = adjustl(c260tmp)
            if (len_trim(c260tmp) > 0) then
                ctrl%custom_slv_file = trim(c260tmp)
                write(*, "(a)") " Input solvent dielectric constant eps_rf (>=1, 0 for inf;"
                write(*, "(a)") " press ENTER directly to use 20.0):"
                read(*, "(a)") c260tmp
                if (len_trim(c260tmp) == 0) then
                    ctrl%custom_slv_eps_rf = 20.0_wp
                else
                    read(c260tmp, *, iostat=ios) t1_in
                    if (ios == 0 .and. (t1_in >= 1.0_wp .or. t1_in <= 0.0_wp)) then
                        ctrl%custom_slv_eps_rf = t1_in
                    else
                        write(*, "(a)") " Invalid dielectric constant; using default 20.0."
                        ctrl%custom_slv_eps_rf = 20.0_wp
                    end if
                end if
                ctrl%isolv_id = N_BUILTIN_SOLVENTS + 1
                ctrl%rcut_ang = 10.0_wp
                slv_ready = .false.; call md_cache_free(cache)
                call prepare_solvent_model(slv_ready)
            end if
        end if

    else if (isel == 1) then
        call walltime(itime1)
        call prepare_solute_from_mem(sol_ready)
        if (.not. sol_ready) cycle solvmenu
        call prepare_solvent_model(slv_ready)
        if (.not. slv_ready) cycle solvmenu

        write(*, "(a,i0,a,i0,a)") " Solute LJ parameters: ", sol%n_gaff2, " GAFF2 + ", sol%n_uff, " UFF fallback"
        tmpchg = sum(sol%q_atm)
        if (abs(tmpchg) < 1.0D-10) tmpchg = 0.0_wp
        write(*, "(a,a,a,f8.5,a)") " Solute charges: ", trim(sol%chg_label), " (sum =", tmpchg, " e)"
        if (slv%eps_rf <= 0.0_wp .or. slv%eps_rf > 1.0D6) then
            num_str = "inf"
        else
            write(num_str, "(f7.2)") slv%eps_rf
            num_str = adjustl(num_str)
        end if
        write(*, "(a,a,a,i0,a,a,a,f4.1,a)") " Solvent: ", trim(slv%name), " (", slv%nsite, &
              " sites, eps_rf=", trim(num_str), ", r_cut=", ctrl%rcut_ang, " A)"

        call run_npt_md(sol, slv, ctrl, cache, ierr)
        if (ierr /= 0) then
            write(*, "(a,i4)") " Error: NPT MD simulation failed, error code:", ierr
            cycle solvmenu
        end if

        call quench_cached_boxes(sol, slv, ctrl, cache, ierr)
        if (ierr /= 0) then
            write(*, "(a,i4)") " Error: Whole-box periodic optimization failed, error code:", ierr
            cycle solvmenu
        end if

        call extract_clusters_from_quenched(sol, slv, ctrl, cache, cres, ierr)
        if (ierr /= 0) then
            write(*, "(a,i4)") " Error: Cluster extraction failed, error code:", ierr
            cycle solvmenu
        end if

        call write_clusters_output(ctrl, sol, slv, cres, ierr)
        call walltime(itime2)
        if (ierr /= 0) then
            write(*, "(a)") " Error: Failed to write output cluster file(s)!"
        else
            if (ctrl%iext_mode == 5) then
                if (cres%n_kept == 1) then
                    write(*, "(/,a,i0,a,i0,a)") " Done! Exported 1 cluster to Nsolv-", &
                          cres%nslv_cl(1), ".xyz (wall time: ", max(0, itime2 - itime1), " s)"
                else
                    write(*, "(/,a,i0,a,i0,a,i0,a,i0,a)") " Done! Exported ", cres%n_kept, &
                          " clusters to Nsolv-", cres%nslv_cl(1), ".xyz .. Nsolv-", &
                          cres%nslv_cl(cres%n_kept), ".xyz (wall time: ", max(0, itime2 - itime1), " s)"
                end if
            else if (ctrl%iout_mode == 1) then
                write(*, "(/,a,i0,a,a,a,i0,a,i0,a)") " Done! Exported ", cres%n_kept, &
                      " clusters to ", trim(ctrl%out_prefix), "1.xyz .. " // &
                      trim(ctrl%out_prefix), cres%n_kept, ".xyz (wall time: ", max(0, itime2 - itime1), " s)"
            else
                write(*, "(/,a,i0,a,a,a,i0,a)") " Done! Exported ", cres%n_kept, &
                      " clusters to ", trim(ctrl%out_file), &
                      " (wall time: ", max(0, itime2 - itime1), " s)"
            end if
            if (ctrl%save_md_traj .and. cache%nmd_frames > 0) then
                write(*, "(a,i0,a)") " Full MD box trajectory saved to " // trim(ctrl%md_traj_file) // &
                      " (", cache%nmd_frames, " frames, with CRYST1)"
            end if
            if (ctrl%iext_mode == 5) then
                write(*, "(a)") " Tip: Change option 6/10 and run option 2 to re-extract immediately."
            else
                write(*, "(a)") " Tip: Change option 6/10/11 and run option 2 to re-extract immediately."
            end if
        end if

    else if (isel == 2 .and. cache%valid .and. sol_ready .and. slv_ready) then
        call walltime(itime1)
        call extract_clusters_from_quenched(sol, slv, ctrl, cache, cres, ierr)
        if (ierr /= 0) then
            write(*, "(a,i4)") " Error: Cluster extraction failed, error code:", ierr
            cycle solvmenu
        end if
        call write_clusters_output(ctrl, sol, slv, cres, ierr)
        call walltime(itime2)
        if (ierr /= 0) then
            write(*, "(a)") " Error: Failed to write output cluster file(s)!"
        else
            if (ctrl%iext_mode == 5) then
                if (cres%n_kept == 1) then
                    write(*, "(/,a,i0,a,i0,a)") " Done! Exported 1 cluster to Nsolv-", &
                          cres%nslv_cl(1), ".xyz (wall time: ", max(0, itime2 - itime1), " s)"
                else
                    write(*, "(/,a,i0,a,i0,a,i0,a,i0,a)") " Done! Exported ", cres%n_kept, &
                          " clusters to Nsolv-", cres%nslv_cl(1), ".xyz .. Nsolv-", &
                          cres%nslv_cl(cres%n_kept), ".xyz (wall time: ", max(0, itime2 - itime1), " s)"
                end if
            else if (ctrl%iout_mode == 1) then
                write(*, "(/,a,i0,a,a,a,i0,a,i0,a)") " Done! Exported ", cres%n_kept, &
                      " clusters to ", trim(ctrl%out_prefix), "1.xyz .. " // &
                      trim(ctrl%out_prefix), cres%n_kept, ".xyz (wall time: ", max(0, itime2 - itime1), " s)"
            else
                write(*, "(/,a,i0,a,a,a,i0,a)") " Done! Exported ", cres%n_kept, &
                      " clusters to ", trim(ctrl%out_file), &
                      " (wall time: ", max(0, itime2 - itime1), " s)"
            end if
        end if

    else if (isel == 3 .and. cache%valid .and. sol_ready .and. slv_ready) then
        write(*, *) "Select format for final equilibrated solvated box:"
        write(*, *) "1 .pdb file (with CRYST1 periodic box record, recommended)"
        write(*, *) "2 .xyz file"
        read(*, *) isel2
        if (isel2 == 1) then
            write(*, *) "Input filename (press ENTER to use solvated_box.pdb):"
            read(*, "(a)") c260tmp
            c260tmp = adjustl(c260tmp)
            if (len_trim(c260tmp) == 0) c260tmp = "solvated_box.pdb"
            call write_box_pdb(c260tmp, sol, slv, cache, ierr)
        else if (isel2 == 2) then
            write(*, *) "Input filename (press ENTER to use solvated_box.xyz):"
            read(*, "(a)") c260tmp
            c260tmp = adjustl(c260tmp)
            if (len_trim(c260tmp) == 0) c260tmp = "solvated_box.xyz"
            call write_box_xyz(c260tmp, sol, slv, cache, ierr)
        else
            cycle solvmenu
        end if
        if (ierr == 0) then
            write(*, "(a)") " Exported final equilibrated box to " // trim(c260tmp)
        else
            write(*, "(a)") " Error: Failed to export " // trim(c260tmp)
        end if

    else if (isel == 4) then
        write(*, *)
        write(*, *) "Select solute atomic charge source:"
        write(*, *) "1 Auto (loaded .chg/.pqr -> ABCG2 -> EEQBC fallback) [Default]"
        write(*, *) "2 ABCG2 (paired with GAFF2, organic molecules)"
        write(*, *) "3 EEQBC (Bond Capacity EEQ, full periodic table Z=1..103)"
        write(*, *) "4 QEq (Charge Equilibration, full periodic table Z=1..103)"
        write(*, *) "5 Load atomic charges from an external .chg or .pqr file"
        read(*, *) isel2
        if (isel2 >= 1 .and. isel2 <= 4) then
            ctrl%ichg_mode = isel2
            sol_ready = .false.; call md_cache_free(cache)
        else if (isel2 == 5) then
            write(*, *) "Input path to external .chg or .pqr file (atom order must match current solute):"
            read(*, "(a)") c260tmp
            c260tmp = adjustl(c260tmp)
            if (len_trim(c260tmp) > 0) then
                ctrl%ichg_mode = 5
                ctrl%ext_chg_file = trim(c260tmp)
                sol_ready = .false.; call md_cache_free(cache)
            end if
        end if

    else if (isel == 5) then
        write(*, *) "Input integer net charge of solute (e.g. 0, -1, 1):"
        read(*, *) ctrl%chgnet_int
        sol_ready = .false.; call md_cache_free(cache)

    else if (isel == 6) then
        write(*, *)
        write(*, "(a)") " Select microsolvation cluster extraction mode:"
        write(*, "(a)") " 1 By min solvent-atom to solute-atom distance <= d_cut [Default]"
        write(*, "(a)") " 2 By fixed number of closest solvent molecules (N_slv)"
        write(*, "(a)") " 3 By solute-solvent interaction energy E_i <= -E_cut"
        write(*, "(a)") " 4 By fixed number of solvents with strongest solute-solvent energy"
        write(*, "(a)") " 5 Series of strongest-bound clusters (Nsolv-N.xyz) from best frame"
        read(*, *) isel2
        if (isel2 == 1) then
            ctrl%iext_mode = 1
            write(*, "(a)") " Presets for solvent-atom to solute-atom distance cutoff d_cut:"
            write(*, "(a)") "   3.0 A : Tight inner contacts (direct H-bonds & closest contacts)"
            write(*, "(a)") "   3.5 A : Complete 1st solvation shell around entire solute"
            write(*, "(a)") "   5.0 A : ~1st + 2nd solvation shells [Recommended default]"
            write(*, "(a)") "   7.0 A : Thick solvation layer (use padding >= 9 A)"
            write(*, "(a)") " Input d_cut in Angstrom (press ENTER directly to use 5.0):"
            read(*, "(a)") c260tmp
            if (len_trim(c260tmp) == 0) then
                ctrl%dist_cut_ang = 5.0_wp
            else
                read(c260tmp, *, iostat=ios) t1_in
                if (ios == 0 .and. t1_in >= 1.5_wp .and. t1_in <= 20.0_wp) then
                    ctrl%dist_cut_ang = t1_in
                else
                    write(*, *) "Invalid cutoff (require 1.5 - 20.0 A); kept unchanged."
                end if
            end if
            if (ctrl%dist_cut_ang > ctrl%pad_ang - 1.0_wp) then
                write(num_str, "(f6.1)") ctrl%dist_cut_ang + 2.0_wp
                write(*, "(a,a,a)") " Note: Increasing box padding (option 9) to >= ", &
                      trim(adjustl(num_str)), " A is recommended."
            end if
        else if (isel2 == 2) then
            ctrl%iext_mode = 2
            write(*, "(a,i0,a)") " Input number of closest solvent molecules (press ENTER for ", &
                  ctrl%nslv_fixed, "):"
            read(*, "(a)") c260tmp
            if (len_trim(c260tmp) > 0) then
                read(c260tmp, *, iostat=ios) isel2
                if (ios == 0 .and. isel2 >= 1) ctrl%nslv_fixed = isel2
            end if
        else if (isel2 == 3) then
            ctrl%iext_mode = 3
            write(*, "(a)") " Presets for attractive interaction threshold E_cut (keep E_i <= -E_cut):"
            write(*, "(a)") "   2.0 kcal/mol : Include weak-to-moderate polar & H-bond contacts"
            write(*, "(a)") "   3.5 kcal/mol : Moderate-to-strong H-bonds & dipole contacts [Default]"
            write(*, "(a)") "   5.0 kcal/mol : Strong direct H-bonds or ionic coordination"
            write(*, "(a)") " Input E_cut in kcal/mol (e.g. 3.5; press ENTER directly to use 3.5):"
            read(*, "(a)") c260tmp
            if (len_trim(c260tmp) == 0) then
                ctrl%ecut_kcal = 3.5_wp
            else
                read(c260tmp, *, iostat=ios) t1_in
                if (ios == 0 .and. abs(t1_in) >= 0.05_wp .and. abs(t1_in) <= 500.0_wp) then
                    ctrl%ecut_kcal = abs(t1_in)
                else
                    write(*, "(a)") " Invalid threshold (require 0.05 - 500.0 kcal/mol); kept unchanged."
                end if
            end if
        else if (isel2 == 4) then
            ctrl%iext_mode = 4
            write(*, "(a,i0,a)") " Input number of strongest-interacting solvents (press ENTER for ", &
                  ctrl%nslv_fixed, "):"
            read(*, "(a)") c260tmp
            if (len_trim(c260tmp) > 0) then
                read(c260tmp, *, iostat=ios) isel2
                if (ios == 0 .and. isel2 >= 1) ctrl%nslv_fixed = isel2
            end if
        else if (isel2 == 5) then
            ctrl%iext_mode = 5
            write(*, "(a)") " Input start, end, and spacing of solvent counts, e.g. 3,9,2"
            write(*, "(a)") " (press ENTER directly to use 1,10,1):"
            read(*, "(a)") c260tmp
            if (len_trim(c260tmp) == 0) then
                ctrl%nser_beg = 1; ctrl%nser_end = 10; ctrl%nser_step = 1
            else
                read(c260tmp, *, iostat=ios) n1_in, n2_in, n3_in
                if (ios /= 0) then
                    n3_in = 1
                    read(c260tmp, *, iostat=ios) n1_in, n2_in
                end if
                if (ios == 0 .and. n1_in >= 1 .and. n2_in >= n1_in .and. n3_in >= 1) then
                    ctrl%nser_beg = n1_in; ctrl%nser_end = n2_in; ctrl%nser_step = n3_in
                else
                    write(*, "(a)") " Invalid input (require 1 <= start <= end and step >= 1); kept unchanged."
                end if
            end if
        end if

    else if (isel == 7) then
        write(*, "(a)") " Input total MD and equilibration time in ps, e.g. 100,20"
        write(*, "(a)") " (press ENTER directly to use recommended 100.0, 20.0):"
        read(*, "(a)") c260tmp
        if (len_trim(c260tmp) == 0) then
            ctrl%t_total_ps = 100.0_wp; ctrl%t_eq_ps = 20.0_wp
        else
            read(c260tmp, *, iostat=ios) t1_in, t2_in
            if (ios == 0 .and. t1_in >= 1.0_wp .and. t2_in >= 0.0_wp .and. t2_in < t1_in) then
                ctrl%t_total_ps = t1_in; ctrl%t_eq_ps = t2_in
            else
                write(*, *) "Invalid input (require total >= 1 ps and 0 <= eq < total); kept unchanged."
            end if
        end if

    else if (isel == 8) then
        write(*, "(a)") " Input temperature (K) and pressure (atm), e.g. 298.15,1.0"
        write(*, "(a)") " (press ENTER directly to use recommended 298.15, 1.00):"
        read(*, "(a)") c260tmp
        if (len_trim(c260tmp) == 0) then
            ctrl%temp_k = 298.15_wp; ctrl%press_atm = 1.0_wp
        else
            read(c260tmp, *, iostat=ios) t1_in, t2_in
            if (ios == 0 .and. t1_in > 10.0_wp .and. t2_in > 0.0_wp) then
                ctrl%temp_k = t1_in; ctrl%press_atm = t2_in
            else
                write(*, *) "Invalid input (require T > 10 K and P > 0 atm); kept unchanged."
            end if
        end if

    else if (isel == 9) then
        write(*, "(a)") " Input solvent box padding per side in A (min 5.0; press ENTER for 8.0):"
        read(*, "(a)") c260tmp
        if (len_trim(c260tmp) == 0) then
            ctrl%pad_ang = 8.0_wp
        else
            read(c260tmp, *, iostat=ios) t1_in
            if (ios == 0) then
                if (t1_in >= 5.0_wp) then
                    ctrl%pad_ang = t1_in
                else
                    write(*, *) "Padding clamped to minimum safe value of 5.0 Angstrom."
                    ctrl%pad_ang = 5.0_wp
                end if
            end if
        end if

    else if (isel == 10) then
        write(*, "(a)") " Input sampled production frames & max exported clusters, e.g. 25,10"
        write(*, "(a)") " (press ENTER directly to use recommended 25, 10):"
        read(*, "(a)") c260tmp
        if (len_trim(c260tmp) == 0) then
            ctrl%nsample = 25; ctrl%nexport = 10
        else
            read(c260tmp, *, iostat=ios) i, isel2
            if (ios == 0 .and. i >= 1 .and. isel2 >= 1) then
                ctrl%nsample = i
                ctrl%nexport = min(isel2, i)
            end if
        end if

    else if (isel == 11 .and. ctrl%iext_mode /= 5) then
        write(*, *)
        write(*, *) "Select cluster export mode:"
        write(*, *) "1 Export top clusters as separate files (cluster_1.xyz, cluster_2.xyz, ...;"
        write(*, *) "  exact per-frame selected solvent count, can vary between files)"
        write(*, *) "2 Export all top clusters into a single multi-frame file (traj.xyz;"
        write(*, *) "  all frames match the solvent count of the #1 best cluster)"
        read(*, *) isel2
        if (isel2 == 1) then
            ctrl%iout_mode = 1
            write(*, *) "Input filename prefix (press ENTER to use cluster_):"
            read(*, "(a)") c260tmp
            c260tmp = adjustl(c260tmp)
            if (len_trim(c260tmp) > 0) then
                ctrl%out_prefix = trim(c260tmp)
            else
                ctrl%out_prefix = "cluster_"
            end if
        else if (isel2 == 2) then
            ctrl%iout_mode = 2
            write(*, *) "Input output multi-frame trajectory filename (press ENTER to use traj.xyz):"
            read(*, "(a)") c260tmp
            c260tmp = adjustl(c260tmp)
            if (len_trim(c260tmp) > 0) then
                ctrl%out_file = trim(c260tmp)
            else
                ctrl%out_file = "traj.xyz"
            end if
        end if

    else if (isel == 12) then
        ctrl%save_md_traj = .not. ctrl%save_md_traj
        if (ctrl%save_md_traj) then
            write(*, *) "Input full MD trajectory filename (press ENTER to use md.pdb):"
            read(*, "(a)") c260tmp
            c260tmp = adjustl(c260tmp)
            if (len_trim(c260tmp) > 0) then
                ctrl%md_traj_file = trim(c260tmp)
            else
                ctrl%md_traj_file = "md.pdb"
            end if
        end if

    else if (isel == 13) then
        call prepare_solute_from_mem(sol_ready)
        if (sol_ready) call print_solute_params(sol)
        call prepare_solvent_model(slv_ready)
        if (slv_ready) call print_solvent_params(slv)

    else if (isel == 14) then
        write(*, *) "Input integer random seed (e.g. 12345; input 0 for clock-based random seed):"
        read(*, *) ctrl%rng_seed
    end if
end do solvmenu

call solute_free(sol)
call solvent_free(slv)
call md_cache_free(cache)
call cluster_res_free(cres)
deallocate(eleidx, xyz_bohr, q_loaded)

contains
    subroutine prepare_solute_from_mem(ok)
    logical, intent(inout) :: ok
    integer :: ier_s
    if (ok) return
    if (has_mol_conn) then
        conn_dim = size(connmat, 1)
        call solute_build_params(ncenter, eleidx, xyz_bohr, .true., conn_dim, connmat, &
                                 has_loaded_chg, q_loaded, ctrl, sol, ier_s)
    else
        call solute_build_params(ncenter, eleidx, xyz_bohr, .false., 1, dummy_conn, &
                                 has_loaded_chg, q_loaded, ctrl, sol, ier_s)
    end if
    if (ier_s == 0) then
        ok = .true.
    else if (ier_s == 10) then
        write(*, "(/,a)") " Error: Failed to locate or load data/gaff2.dat!"
        write(*, "(a)")   " Please ensure gaff2.dat exists in ./data/ or $Multiwfnpath/data/."
    else if (ier_s == 2) then
        write(*, "(/,a)") " Error: Overlapping atoms detected in solute geometry (< 0.1 Angstrom)!"
    else if (ier_s == 3) then
        write(*, "(/,a)") " Error: Failed to obtain solute atomic charges!"
        write(*, "(a)")   " Check net charge (option 5) or select another charge source (option 4)."
    else
        write(*, "(/,a,i4)") " Error: Failed to initialize solute parameters, error code:", ier_s
    end if
    end subroutine prepare_solute_from_mem

    subroutine prepare_solvent_model(ok)
    logical, intent(inout) :: ok
    integer :: ier_v
    if (ok) return
    call solvent_build_model(ctrl, slv, ier_v)
    if (ier_v == 0) then
        ok = .true.
    else if (ier_v == 10) then
        write(*, "(/,a)") " Error: Failed to locate or load data/gaff2.dat for solvent!"
    else if (ier_v == 20) then
        write(*, "(/,a)") " Error: Cannot open custom solvent file: " // trim(ctrl%custom_slv_file)
    else if (ier_v == 21) then
        write(*, "(/,a)") " Error: Unsupported custom solvent file extension (use .xyz/.mol2/.chg/.pqr)!"
    else if (ier_v == 22 .or. ier_v == 23) then
        write(*, "(/,a)") " Error: Failed to parse coordinates or elements from custom solvent file!"
    else if (ier_v == 2) then
        write(*, "(/,a)") " Error: Overlapping atoms detected in custom solvent geometry!"
    else if (ier_v == 3) then
        write(*, "(/,a)") " Error: Failed to obtain atomic charges for custom solvent!"
    else
        write(*, "(/,a,i4)") " Error: Failed to initialize solvent model, error code:", ier_v
    end if
    end subroutine prepare_solvent_model
end subroutine solvater_main
