!!!-------- Summary of routines for atomic charges solely depending on geometry information
!EEM !Calculate EEM charges, including interface (calcEEM_core, genEEMparm)
!gasteiger !Calculate Gasteiger (PEOE) charges
!QEq !Calculate Charge Equilibration (QEq) and EQEq charges, including interface and shared PBC/solver helpers
!EEQBC !Calculate EEQBC charges, including interface (calcEEQBC_core, genEEQBCparm, eeqbc_rvdw)
!MMFF94 !Calculate MMFF94 atomic charges from elements, 3D coordinates, and net charge (calcMMFF94_core, mmff94_to_sybyl, mmff94_perceive_3d, mmff94_core, mmff94_load_params)
!AM1BCC !ABCG2 !Calculate AM1-BCC and ABCG2 (AmberTools 26) atomic charges using native AM1 NDDO SCF (semiempirical.f90) (AM1BCC, ABCG2, am1bcc_ui, calcAM1BCC_core, calcAM1BCC_engine, am1bcc_load_params_ver, am1bcc_set_aromaticity, am1bcc_assign_bond_types, am1bcc_assign_atom_types_ver, am1bcc_find_equiv_groups)


!!----------------------------------------
!!--------- Calculate EEM charge ---------
!!----------------------------------------
subroutine EEM
use defvar
use util
implicit real*8 (a-h,o-z)
integer,parameter :: maxBO=3 !Maximum of possible bond order
character c200tmp*200
real*8 xyz_bohr(3,ncenter),atmA(ncenter),atmB(ncenter),qarr(ncenter),cellv(3,3),dipvec(3),tvec_tmp(3)
real*8 kappa,Aparm(nelesupp,maxBO),Bparm(nelesupp,maxBO) !If parameter is -1, means undefined parameter
real*8 chgnet,chieq,dipnorm,tmpchg,rself,rselfmin
integer iele,ierr,nlim1,nlim2,nlim3,n1,n2,n3

if (ifiletype/=11.and.ifiletype/=13) then
	write(*,"(/,a)") " Warning: Commonly MDL Molfile (.mol) or .mol2 file should be used as input file, &
	&because it contains bond information, which is needed by present function. If you want to let Multiwfn &
	&guess interatomic connectivity and then calculate EEM charges, you can input ""g"", however bond &
	&multiplicity cannot be determined in this way, and thus the EEM charges may be problematic if the &
	&employed EEM parameters explicitly involve bond multiplicity"
	write(*,*) "If you simply want to return, press ENTER button"
	read(*,"(a)") c200tmp
	if (index(c200tmp,'g')/=0.or.index(c200tmp,'G')/=0) then
		call genconnmat(1,1)
	else
		return
	end if
end if

!Determine default net charge from loaded file information if available
if (loadcharge/=-99) then
	chgnet=dble(loadcharge)
else if (nelec>0D0) then
	tmpchg=sum(a(:)%charge)-nelec
	if (abs(tmpchg-nint(tmpchg))<1D-3) then
		chgnet=dble(nint(tmpchg))
	else
		chgnet=tmpchg
	end if
else
	chgnet=0D0
end if

iparmset=2
call genEEMparm(iparmset,kappa,Aparm,Bparm)
isel2=-10
	
EEMcyc: do while(.true.)
	write(*,*)
	write(*,*) "           ------ Electronegativity Equalization Method (EEM) ------"
	write(*,*) "-1 Return"
	write(*,*) "0 Start calculation"
	write(*,*) "1 Choose EEM parameters"
	write(*,"(a,f8.3)") " 2 Set net charge, current:",chgnet
	read(*,*) isel
	if (isel==-1) then
		return
	else if (isel==1) then
		do while(.true.)
			if (isel2/=-1) then
				write(*,*)
				write(*,*) "Present EEM parameters:"
				write(*,"(' kappa',f12.6)") kappa
				do iele=1,nelesupp
					do imulti=1,maxBO
						if (Aparm(iele,imulti)/=-1) write(*,"(1x,a,'  Multiplicity:',i2,'    A:',f9.5, '    B:',f9.5)") &
						ind2name(iele),imulti,Aparm(iele,imulti),Bparm(iele,imulti)
					end do
				end do
			end if
			write(*,*)
			write(*,*) "-2 Return"
			write(*,*) "-1 Export present parameters to external file"
			write(*,*) "0 Load parameters from external file"
			write(*,*) "1 Use parameters fitted to HF/STO-3G Mulliken charge, IJMS, 8, 572 (2007)"
			write(*,*) "2 Use parameters fitted to B3LYP/6-31G* CHELPG charge, JCC, 30, 1174 (2009)"
			write(*,*) "3 Use parameters fitted to HF/6-31G* CHELPG charge, JCC, 30, 1174 (2009)"
			write(*,*) "4 Use parameters fitted to B3LYP/6-311G* NPA charge, J Cheminform, 8, 57(2016)"
			read(*,*) isel2
			if (isel2==-2) then
				exit
			else if (isel2==-1) then
				open(10,file="EEMparm.txt",status="replace")
				write(10,"(f12.6)") kappa
				do iele=1,nelesupp
					do imulti=1,maxBO
						if (Aparm(iele,imulti)/=-1) write(10,"(1x,a,i3,2f9.5)") ind2name(iele),imulti,Aparm(iele,imulti),Bparm(iele,imulti)
					end do
				end do
				close(10)
				write(*,*) "Parameters have been exported to EEMparm.txt in current folder"
			else if (isel2==0) then
				write(*,*) "Input path of parameter file, e.g. C:\aqours.txt"
				do while(.true.)
					read(*,"(a)") c200tmp
					inquire(file=c200tmp,exist=alive)
					if (alive) exit
					write(*,*) "Cannot find the file, input again"
				end do
				Aparm=-1
				Bparm=-1
				open(10,file=c200tmp,status="old")
				read(10,*) kappa
				nload=0
				do while(.true.)
					read(10,*,iostat=ierror) c200tmp,imulti,tmpA,tmpB
					if (ierror/=0) exit
                    call elename2idx(c200tmp,iele)
					Aparm(iele,imulti)=tmpA
					Bparm(iele,imulti)=tmpB
					nload=nload+1
				end do
				write(*,"(' Loaded',i5,' entries')") nload
				close(10)
			else
				call genEEMparm(isel2,kappa,Aparm,Bparm)
			end if
		end do
	else if (isel==2) then
		write(*,*) "Input net charge of the system, e.g. -1"
		read(*,*) chgnet
	else if (isel==0) then
		write(*,*) "Calculating..."
		write(*,*)
		!Assign per-atom EEM parameters and coordinates
		do iatm=1,ncenter
			iele=a(iatm)%index
			if (iele<1.or.iele>nelesupp) then
				write(*,"(' Error: Atom',i6,'(',a2,') is not a supported element (index=',i4,')!')") &
				iatm,a(iatm)%name,iele
				cycle EEMcyc
			end if
			imulti=maxval(connmat(iatm,:))
			if (imulti==0.and.ifPBC>0) then
				nlim1=1
				if (ifPBC>=2) then
					nlim2=1
				else
					nlim2=0
				end if
				if (ifPBC==3) then
					nlim3=1
				else
					nlim3=0
				end if
				rselfmin=1D99
				do n1=-nlim1,nlim1
					do n2=-nlim2,nlim2
						do n3=-nlim3,nlim3
							if (n1==0.and.n2==0.and.n3==0) cycle
							tvec_tmp=dble(n1)*cellv1(:)+dble(n2)*cellv2(:)+dble(n3)*cellv3(:)
							rself=sqrt(sum(tvec_tmp**2))
							if (rself<rselfmin) rselfmin=rself
						end do
					end do
				end do
				if (rselfmin<bondcrit*2D0*covr(iele)) imulti=1
			end if
			if (imulti>maxBO) then
				write(*,"(' Error: Multiplicity of atom',i5,' (',i2,') exceeded upper limit (',i2,')!')") iatm,imulti,maxBO
                write(*,"(a)") " The present EEM parameters do not support such bonding status, &
                &or connectivity in your input file is wrong"
				cycle EEMcyc
            else if (imulti<=0) then
				write(*,"(' Error: Atom',i5,'(',a,') is not bonded to any atom!')") iatm,a(iatm)%name
                write(*,"(a)") " The present EEM parameters do not support such bonding status, &
                &or connectivity in your input file is wrong"
				cycle EEMcyc
			end if
			if (Aparm(iele,imulti)==-1D0.or.Bparm(iele,imulti)==-1D0) then
				write(*,"(' Error: Parameter for atom',i5,'(',a,') is unavailable!')") iatm,a(iatm)%name
				cycle EEMcyc
			end if
			atmA(iatm)=Aparm(iele,imulti)
			atmB(iatm)=Bparm(iele,imulti)
			xyz_bohr(1,iatm)=a(iatm)%x
			xyz_bohr(2,iatm)=a(iatm)%y
			xyz_bohr(3,iatm)=a(iatm)%z
		end do

		cellv(:,1)=cellv1(:)
		cellv(:,2)=cellv2(:)
		cellv(:,3)=cellv3(:)

		if (ifPBC==3) then
			write(*,"(/,a)") " 3D periodic boundary condition is enabled (Ewald summation)"
		else if (ifPBC==2) then
			write(*,"(/,a)") " 2D periodic boundary condition is enabled (2D-corrected Ewald summation)"
		else if (ifPBC==1) then
			write(*,"(/,a)") " 1D periodic boundary condition is enabled (1D periodic lattice summation)"
		end if
		if ((ifPBC==1.or.ifPBC==2).and.abs(chgnet)>1D-6) then
			write(*,"(a)") " Warning: Net charge is non-zero under 1D/2D PBC; periodic EEM assumes neutral cells."
		end if

		call calcEEM_core(ncenter,xyz_bohr,atmA,atmB,kappa,chgnet,ifPBC,cellv,&
		b2a,nthreads,qarr,chieq,ierr)
		if (ierr==2) then
			write(*,*) "Error: Overlapping atoms detected (interatomic distance < 1E-6 Bohr)!"
			cycle EEMcyc
		else if (ierr==3) then
			write(*,*) "Error: Linear system solver (DGESV) failed (singular matrix)!"
			cycle EEMcyc
		else if (ierr==5) then
			write(*,*) "Error: Invalid or degenerate periodic cell vectors!"
			cycle EEMcyc
		end if

		do iatm=1,ncenter
			write(*,"(' EEM charge of atom',i8,'(',a,'):',f15.10)") iatm,a(iatm)%name,qarr(iatm)
		end do
		write(*,"(/,' Sum of atomic charges:',f14.8)") sum(qarr(:))
		write(*,"(' Electronegativity:',f12.6)") chieq
		if (ifPBC==0.and.abs(chgnet)<1D-6) then
			dipvec(1)=sum(qarr(:)*xyz_bohr(1,:))
			dipvec(2)=sum(qarr(:)*xyz_bohr(2,:))
			dipvec(3)=sum(qarr(:)*xyz_bohr(3,:))
			dipnorm=sqrt(sum(dipvec(:)**2))*au2debye
			write(*,"(' Dipole moment (X/Y/Z):',3f10.4,' Debye   Total:',f10.4,' Debye')") &
			dipvec(:)*au2debye,dipnorm
		end if
		if (allocated(frag1)) then
			write(*,"(' Fragment charge:',f14.8)") sum(qarr(frag1))
		end if
        call outatmchg(10,qarr(:))
	end if

end do EEMcyc
end subroutine

!!---- Core computational engine for EEM atomic charges
!! Supports isolated (ifpbc_in=0) and 1D/2D/3D periodic systems (ifpbc_in=1,2,3).
!! ierr=0: success; 2: overlapping atoms; 3: singular linear system;
!!      5: invalid or degenerate periodic cell vectors
subroutine calcEEM_core(natm,xyz_bohr,atmA,atmB,kappa,chgnet,ifpbc_in,cellv,&
b2a_val,nthr,qarr,chieq,ierr)
implicit none
integer,intent(in) :: natm,ifpbc_in,nthr
real*8,intent(in) :: xyz_bohr(3,natm),atmA(natm),atmB(natm),kappa,chgnet,cellv(3,3),b2a_val
real*8,intent(out) :: qarr(natm),chieq
integer,intent(out) :: ierr

integer i,j,noverlap,nclamped,isolerr
real*8,allocatable :: Jmat(:,:),J_LR(:,:)
real*8 atmqmin(natm),atmqmax(natm),cellv_eff(3,3),Hinv(3,3),hperp(3)
real*8 a1(3),a2(3),c12(3),z_axis(3)
real*8 r2,r_ang,k_ang,area,zmin,zmax,zval,al1,al2,Lz,alen,rcut_ewald
logical clamped(natm)

ierr=0
qarr=0D0
chieq=0D0
atmqmin=-14D0
atmqmax=14D0
k_ang=kappa/b2a_val

if (ifpbc_in==0) then
    if (natm==1) then
        qarr(1)=chgnet
        chieq=atmA(1)+atmB(1)*qarr(1)
        return
    end if

    allocate(Jmat(natm,natm))
    Jmat=0D0
    do i=1,natm
        Jmat(i,i)=atmB(i)
    end do

    noverlap=0
    !$OMP parallel do shared(Jmat,xyz_bohr,natm,b2a_val,kappa) &
    !$OMP private(i,j,r2,r_ang) reduction(+:noverlap) schedule(dynamic) num_threads(nthr)
    do i=1,natm-1
        do j=i+1,natm
            r2=(xyz_bohr(1,i)-xyz_bohr(1,j))**2+(xyz_bohr(2,i)-xyz_bohr(2,j))**2+&
               (xyz_bohr(3,i)-xyz_bohr(3,j))**2
            if (r2<1D-12) then
                noverlap=noverlap+1
                cycle
            end if
            r_ang=sqrt(r2)*b2a_val
            Jmat(i,j)=kappa/r_ang
            Jmat(j,i)=Jmat(i,j)
        end do
    end do
    !$OMP end parallel do
    if (noverlap>0) then
        deallocate(Jmat)
        ierr=2
        return
    end if
else
    allocate(J_LR(natm,natm),Jmat(natm,natm))
    J_LR=0D0
    Jmat=0D0
    cellv_eff=0D0
    Hinv=0D0
    hperp=1D0

    if (ifpbc_in==3) then
        cellv_eff=cellv
        z_axis=0D0
        call build_qeq_ewald3d(natm,xyz_bohr,cellv_eff,.false.,z_axis,nthr,J_LR,rcut_ewald,Hinv,hperp,ierr)
    else if (ifpbc_in==2) then
        a1=cellv(:,1)
        a2=cellv(:,2)
        c12(1)=a1(2)*a2(3)-a1(3)*a2(2)
        c12(2)=a1(3)*a2(1)-a1(1)*a2(3)
        c12(3)=a1(1)*a2(2)-a1(2)*a2(1)
        area=sqrt(sum(c12**2))
        if (area<1D-8) then
            deallocate(J_LR,Jmat)
            ierr=5
            return
        end if
        z_axis=c12/area
        zmin=dot_product(xyz_bohr(:,1),z_axis)
        zmax=zmin
        do i=2,natm
            zval=dot_product(xyz_bohr(:,i),z_axis)
            if (zval<zmin) zmin=zval
            if (zval>zmax) zmax=zval
        end do
        al1=sqrt(sum(a1**2))
        al2=sqrt(sum(a2**2))
        Lz=max(3D0*(zmax-zmin)+40D0,3D0*max(al1,al2))
        cellv_eff(:,1)=a1
        cellv_eff(:,2)=a2
        cellv_eff(:,3)=Lz*z_axis
        call build_qeq_ewald3d(natm,xyz_bohr,cellv_eff,.true.,z_axis,nthr,J_LR,rcut_ewald,Hinv,hperp,ierr)
    else if (ifpbc_in==1) then
        alen=sqrt(sum(cellv(:,1)**2))
        if (alen<1D-6) then
            deallocate(J_LR,Jmat)
            ierr=5
            return
        end if
        call build_qeq_pbc1d(natm,xyz_bohr,cellv(:,1),nthr,J_LR,ierr)
    else
        deallocate(J_LR,Jmat)
        ierr=5
        return
    end if

    if (ierr/=0) then
        deallocate(J_LR,Jmat)
        return
    end if

    do j=1,natm
        do i=1,natm
            Jmat(i,j)=k_ang*J_LR(i,j)
        end do
        Jmat(j,j)=Jmat(j,j)+atmB(j)
    end do
    deallocate(J_LR)
end if

call solve_QEq_system(natm,Jmat,atmA,atmqmin,atmqmax,chgnet,0,qarr,chieq,clamped,nclamped,isolerr)
if (isolerr/=0) ierr=3
deallocate(Jmat)
end subroutine

!---- Generate EEM parameters
subroutine genEEMparm(iset,kappa,Aparm,Bparm)
use defvar
integer,parameter :: maxBO=3 !Maximum of bond order
real*8 kappa,Aparm(nelesupp,maxBO),Bparm(nelesupp,maxBO)
Aparm=-1
Bparm=-1
if (iset==1) then !Parameters fitted to Mulliken charge at HF/STO-3G, Int. J. Mol. Sci., 8, 572-582 (2007)
	write(*,"(a)") " Parameters have been set to those fitted to Mulliken charges at HF/STO-3G, see Int. J. Mol. Sci., 8, 572-582 (2007)"
	kappa=0.44D0
	Aparm(1,1)= 2.396D0  !H
	Bparm(1,1)= 0.959D0
	Aparm(6,1)= 2.459D0  !C,multi=1
	Bparm(6,1)= 0.611D0
	Aparm(7,1)= 2.597D0  !N,multi=1
	Bparm(7,1)= 0.790D0
	Aparm(8,1)= 2.625D0  !O,multi=1
	Bparm(8,1)= 0.858D0
	Aparm(16,1)= 2.407D0  !S,multi=1
	Bparm(16,1)= 0.491D0
	Aparm(6,2)= 2.464D0  !C,multi=2
	Bparm(6,2)= 0.565D0
	Aparm(7,2)= 2.554D0  !N,multi=2
	Bparm(7,2)= 0.611D0
	Aparm(8,2)= 2.580D0  !O,multi=2
	Bparm(8,2)= 0.691D0
else if (iset==2) then !Parameters fitted to MK charges at B3LYP/6-31G*, J. Comput. Chem., 30, 1174 (2009)
	write(*,"(a)") " Parameters have been set to those fitted to MK charges at B3LYP/6-31G*, see J. Comput. Chem., 30, 1174 (2009)"
	kappa=0.302D0
	Aparm(35,1)= 2.659D0  !Br,multi=1
	Bparm(35,1)= 1.802D0
	Aparm(6,1)= 2.482D0  !C,multi=1
	Bparm(6,1)= 0.464D0
	Aparm(17,1)= 2.519D0  !Cl,multi=1
	Bparm(17,1)= 1.450D0
	Aparm(9,1)= 3.577D0  !F,multi=1
	Bparm(9,1)= 3.419D0
	Aparm(1,1)= 2.385D0  !H,multi=1
	Bparm(1,1)= 0.737D0
	Aparm(7,1)= 2.595D0  !N,multi=1
	Bparm(7,1)= 0.468D0
	Aparm(8,1)= 2.825D0  !O,multi=1
	Bparm(8,1)= 0.844D0
	Aparm(16,1)= 2.452D0  !S,multi=1
	Bparm(16,1)= 0.362D0
	Aparm(30,1)= 2.298D0  !Zn,multi=1
	Bparm(30,1)= 0.420D0
	Aparm(6,2)= 2.464D0  !C,multi=2
	Bparm(6,2)= 0.392D0
	Aparm(7,2)= 2.556D0  !N,multi=2
	Bparm(7,2)= 0.377D0
	Aparm(8,2)= 2.789D0  !O,multi=2
	Bparm(8,2)= 0.834D0
else if (iset==3) then !Parameters fitted to MK charges at HF/6-31G*, J. Comput. Chem., 30, 1174 (2009)
	write(*,"(a)") " Parameters have been set to those fitted to MK charges at HF/6-31G*, see J. Comput. Chem., 30, 1174 (2009)"
	kappa=0.227D0
	Aparm(35,1)= 2.615D0  !Br,multi=1
	Bparm(35,1)= 1.436D0
	Aparm(6,1)= 2.481D0  !C,multi=1
	Bparm(6,1)= 0.373D0
	Aparm(17,1)= 2.517D0  !Cl,multi=1
	Bparm(17,1)= 1.043D0
	Aparm(9,1)= 3.991D0  !F,multi=1
	Bparm(9,1)= 3.594D0
	Aparm(1,1)= 2.357D0  !H,multi=1
	Bparm(1,1)= 0.688D0
	Aparm(7,1)= 2.585D0  !N,multi=1
	Bparm(7,1)= 0.329D0
	Aparm(8,1)= 2.870D0  !O,multi=1
	Bparm(8,1)= 0.717D0
	Aparm(16,1)= 2.450D0  !S,multi=1
	Bparm(16,1)= 0.269D0
	Aparm(30,1)= 2.185D0  !Zn,multi=1
	Bparm(30,1)= 0.375D0
	Aparm(6,2)= 2.475D0  !C,multi=2
	Bparm(6,2)= 0.292D0
	Aparm(7,2)= 2.556D0  !N,multi=2
	Bparm(7,2)= 0.288D0
	Aparm(8,2)= 2.757D0  !O,multi=2
	Bparm(8,2)= 0.621D0
else if (iset==4) then !Parameters fitted to NPA charges at B3LYP/6-311G*, see J. Cheminform., 8, 57 (2016)
!The data were taken from "13321_2016_171_MOESM5_ESM.rar Additional file 5" of supplmental material
!13321_2016_171_MOESM5_ESM\neemp\ideal_q1\set3_DE_RMSD_B3LYP_6311Gd_NPA_cross_ideal\output_set3_DE_RMSD_B3LYP_6311Gd_NPA_cross_ideal_all
	write(*,"(a)") " Parameters have been set to those fitted to NPA charges at B3LYP/6-311G*, they were extracted from SI of J. Cheminform., 8, 57 (2016)"
	kappa=0.4024D0
	Aparm(1,1)= 2.4598D0  !H,multi=1
	Bparm(1,1)= 0.9120D0
	Aparm(6,1)= 2.5957D0  !C,multi=1
	Bparm(6,1)= 0.5083D0
	Aparm(6,2)= 2.6029D0  !C,multi=2
	Bparm(6,2)= 0.5021D0
	Aparm(6,3)= 2.5326D0  !C,multi=3
	Bparm(6,3)= 0.5932D0
	Aparm(7,1)= 2.7802D0  !N,multi=1
	Bparm(7,1)= 0.7060D0
	Aparm(7,2)= 2.7141D0  !N,multi=2
	Bparm(7,2)= 0.5366D0
	Aparm(7,3)= 2.6391D0  !N,multi=3
	Bparm(7,3)= 0.5171D0
	Aparm(8,1)= 2.9496D0  !O,multi=1
	Bparm(8,1)= 0.8264D0
	Aparm(8,2)= 2.8595D0  !O,multi=2
	Bparm(8,2)= 0.6589D0
	Aparm(9,1)= 2.9165D0  !F,multi=1
	Bparm(9,1)= 0.8427D0
	Aparm(15,2)= 2.1712D0  !P,multi=2
	Bparm(15,2)= 0.4802D0
	Aparm(16,1)= 2.5234D0  !S,multi=1
	Bparm(16,1)= 0.3726D0
	Aparm(16,2)= 2.5334D0  !S,multi=2
	Bparm(16,2)= 0.3519D0
	Aparm(17,1)= 2.5625D0  !Cl,multi=1
	Bparm(17,1)= 0.9863D0
	Aparm(35,1)= 2.4772D0  !Br,multi=1
	Bparm(35,1)= 1.2131D0
end if
end subroutine



!!--------------- Calculate Gasteiger charges
!Parameter comes from its original paper: Tetrahedron, 36, 3219 (1980)
!
!Can compare: obabel 1.mol -osmi --partialcharge gasteiger --print (result is always identical to Avogadro)
!But for conjugated systems, the result of present code is somewhat different to those.
!
!Can also compare: antechamber -i 1.mol2 -fi mol2 -o test.prepin -fo prepi -c gas
!The charges produced by present code are identical and directly comparable to those in the intermediate file ANTECHAMBER_PREP.AC
subroutine gasteiger
use defvar
use util
implicit real*8 (a-h,o-z)
character selectyn
integer,parameter :: maxbond=4
integer eleidx
!The a,b,c and initial charge. Row is element index, column corresponds to number of bonds (hybridzation state)
real*8 parma(nelesupp,maxbond),parmb(nelesupp,maxbond),parmc(nelesupp,maxbond),initchg(nelesupp,maxbond)
real*8 atom_a(ncenter),atom_b(ncenter),atom_c(ncenter),delta_q(ncenter),eleneg(ncenter),elenegQ1(ncenter),charge(ncenter)
integer nbond(ncenter) !Number of bonds of each atom
integer bondlist(ncenter,maxbond) !(i,j) element is the index of the jth atom that connected to atom i

!Parameters are extracted from original paper, while a few are supplemented by consulting GASPARM.dat in AmberTools
!Despite nearly ionic atom type is available in GASPARM.dat, they are not taken into account, because they only occur in very rare cases such H2SO4, H3PO4...
parma=0;parmb=0;parmc=0;initchg=0
!H
parma(1,1)=7.17D0; parmb(1,1)=6.24D0; parmc(1,1)=-0.56D0 !One bond
!C
parma(6,1:2)=10.39D0; parmb(6,1:2)=9.45D0; parmc(6,1:2)=0.73D0 !1 or 2 bonds
parma(6,3)=8.79D0;  parmb(6,3)=9.32D0; parmc(6,3)=1.51D0 !3 bonds
parma(6,4)=7.98D0;  parmb(6,4)=9.18D0; parmc(6,4)=1.88D0 !4 bonds
!N
parma(7,1)=15.68D0; parmb(7,1)=11.70D0; parmc(7,1)=-0.27D0 !One bond
parma(7,2)=12.87D0; parmb(7,2)=11.15D0; parmc(7,2)=0.85D0 !Two bonds
parma(7,3)=11.54D0; parmb(7,3)=10.82D0; parmc(7,3)=1.36D0 !Three bonds. The parameter of N in sp2 state will be assigned later
parma(7,4)= 0.00D0; parmb(7,4)=11.86D0; parmc(7,4)=11.86D0 !Four bonds
!P
parma(15,:)=8.90D0; parmb(15,:)=8.24D0; parmc(15,:)=0.96D0
!O
parma(8,1)=17.07D0; parmb(8,1)=13.79D0; parmc(8,1)=0.47D0 !One bond
parma(8,2)=14.18D0; parmb(8,2)=12.92D0; parmc(8,2)=1.39D0 !Two bonds
!S
parma(16,1)=10.88D0; parmb(16,1)=9.485D0; parmc(16,1)=1.325D0 !One bond
parma(16,2:3)=10.14D0; parmb(16,2:3)=9.13D0; parmc(16,2:3)=1.38D0 !Two or three bonds
parma(16,4)=12.00D0; parmb(16,4)=10.805D0; parmc(16,4)=1.195D0 !Four bonds
!F
parma(9,1)=14.66D0; parmb(9,1)=13.85D0; parmc(9,1)=2.31D0 !One bond
!Cl
parma(17,1)=11.00D0; parmb(17,1)=9.69D0; parmc(17,1)=1.35D0 !One bond
!Br
parma(35,1)=10.08D0; parmb(35,1)=8.47D0; parmc(35,1)=1.16D0 !One bond
!I
parma(53,1)=9.90D0; parmb(53,1)=7.96D0; parmc(53,1)=0.96D0 !One bond

!Below are GASPARM.dat in AmberTools. The ones not explicitly taken into account in Multiwfn is labelled with *
!Antechamber first determines Amber atom types, then convert to Gasgeiter types according to ATOMTYPE_GAS.DEF,&
!then checks GASPARM.DAT to determine actual parameters, finally invokes "charge.c" to carry out Gasteiger calculation.&
!The resulting Gasteiger type can be found from intermediate file ANTECHAMBER_GAS_AT.AC
!The O1 in the following information corresponds to oxygen in =O case
!                  a       b       c      d     formal_charge
! GASPARM	h	  7.17	  6.24	 -0.56	 20.02	  0.00  !numbond=1
! GASPARM	c1	 10.39	  9.45	  0.73	 20.57	  0.00  !numbond=1 or 2
! GASPARM	c2	  8.79	  9.32	  1.51	 19.62	  0.00  !numbond=3
! GASPARM	c3	  7.98	  9.18	  1.88	 19.04	  0.00  !numbond=4
!*GASPARM	cg	  8.79	  9.32	  1.51	 19.62	  0.04  !numbond=3 (N3,N3,N3)
! GASPARM	n1	 15.68	 11.70	 -0.27	 27.11	  0.00  !numbond=1
! GASPARM	n2	 12.87	 11.15	  0.85	 24.87	  0.00  !numbond=2
! GASPARM	n3	 11.54	 10.82	  1.36	 23.72	  0.00  !numbond=3
! GASPARM	na 	 12.32	 11.20	  1.34	 24.86	  0.00  !numbond=3 Sp2 N with three connected atoms, e.g. piptide bond
!*GASPARM	na+	 12.32	 11.20	  1.34	 24.86	  1.00  !numbond=3 charged na
!*GASPARM	ng	 12.32	 11.20	  1.34	 24.86	  0.32  !numbond=3 (C3(N3,N3))
! GASPARM	n4	  0.00	 11.86	 11.86	 23.72	  1.00  !numbond=4
! GASPARM	o2	 17.07	 13.79	  0.47	 31.33	  0.00  !numbond=1
! GASPARM	o3	 14.18	 12.92	  1.39	 28.49	  0.00  !numbond=2
!*GASPARM	o-1	 17.07	 13.79	  0.47	 31.33	 -1.00  !numbond=1 (C4)
!*GASPARM	o-2	 17.07	 13.79	  0.47	 31.33	 -0.50  !numbond=1 (C3(O1))
! GASPARM	os	 17.07	 13.79	  0.47	 31.33	 -1.00  !numbond=1 (S4) or (S3)
!*GASPARM	op#	 17.07	 13.79	  0.47	 31.33	 -1.00  !numbond=1 (P4(O1,O1,O1))
!*GASPARM	op	 17.07	 13.79	  0.47	 31.33	 -0.50  !numbond=1 (P4(O1))
!*GASPARM	op=	 17.07	 13.79	  0.47	 31.33	 -0.67  !numbond=1 (P4(O1,O1))
! GASPARM	s	 10.14	  9.13	  1.38	 20.65	  0.00  !General, numbond=2
! GASPARM	s3	 10.14	  9.13	  1.38	 20.65	  0.00  !General, numbond=2
! GASPARM	s2	 10.88	  9.485	  1.325	 21.69	  0.00  !numbond=1
!*GASPARM	s-1	 10.88	  9.485	  1.325	 21.69	 -1.00  !numbond=1 (C4)
! GASPARM	so	 10.14	  9.13	  1.38	 20.65	  1.00  !numbond=3 (O1)
! GASPARM	so1	 12.00	 10.805	  1.195	 24.00	  1.00  !numbond=4 (O1)
! GASPARM	so2	 12.00	 10.805	  1.195	 24.00	  2.00  !numbond=4 (O1,O1)
! GASPARM	so3	 12.00	 10.805	  1.195	 24.00	  3.00  !numbond=4 (O1,O1,O1)
! GASPARM	so4	 12.00	 10.805	  1.195	 24.00	  4.00  !numbond=4 (O1,O1,O1,O1)
! GASPARM	f	 14.66	 13.85	  2.31	 30.82	  0.00  !numbond=1
! GASPARM	cl	 11.00	  9.69	  1.35	 22.04	  0.00  !numbond=1
! GASPARM	br	 10.08	  8.47	  1.16	 19.71	  0.00  !numbond=1
! GASPARM	i	  9.90	  7.96	  0.96	 18.82	  0.00  !numbond=1
! GASPARM	p	  8.90	  8.24	  0.96	 18.10	  0.00  !General P
!*GASPARM	p#	  8.90	  8.24	  0.96	 18.10	  1.00  !numbond=4 (O1,O1,O1,O1)
!*GASPARM	p=	  8.90	  8.24	  0.96	 18.10	  0.01  !numbond=4 (O1,O1,O1)
!*GASPARM	pn	  8.90	  8.24	  0.96	 18.10	  0.00  !numbond=4 (O1,O1)
!Note: It is not necessary to consider p=, pn, p#, op#, op op=. &
!I tested H3PO4, H2CH3PO4, Antechamber identify all phosporous as p, &
!hydroxyl oxygen is identified as o3, =O as o2, the result is identical to Antechamber. It seems that only when P connected to multiple =O &
!the case will be come more complicated, but this situation is quite rare and thus not needed to consider

call genconnmat(1,1)
write(*,*)

nbond=0
charge=0
!Assign a,b,c parameters to each atom
!nbond array is fully constructed after this looping
write(*,*) "Determined parameters:"
do iatm=1,ncenter
    do jatm=1,ncenter
        if (connmat(iatm,jatm)/=0) then
            nbond(iatm)=nbond(iatm)+1
            if (nbond(iatm)>maxbond) then
                write(*,"(a,i5,a)") " Error: Number of bonds of atom",iatm," exceeded 4, in this case Gasteiger charge cannot be calculated!"
                write(*,*) "Press ENTER button to return"
                read(*,*)
                return
            end if
            bondlist(iatm,nbond(iatm))=jatm
        end if
    end do
    eleidx=a(iatm)%index
    atom_a(iatm)=parma(eleidx,nbond(iatm))
    atom_b(iatm)=parmb(eleidx,nbond(iatm))
    atom_c(iatm)=parmc(eleidx,nbond(iatm))
    
    !Special case: Sp2 N with three bonds, i.e. "GASPARM na"
    !Determine this according to distance of N to the plane defined by the connected three atoms
    !This rule is different to Antechamber, which determines based on complicated connectivity and atomic property, meantime .mol2 must be used
    !Evidently, the current rule is more strict and any format could be used, however the geometry should be optimized first, e.g. PM7
    if (eleidx==7.and.nbond(iatm)==3) then
        i1=bondlist(iatm,1)
        i2=bondlist(iatm,2)
        i3=bondlist(iatm,3)
        dist=potpledis(a(i1)%x,a(i1)%y,a(i1)%z,a(i2)%x,a(i2)%y,a(i2)%z,a(i3)%x,a(i3)%y,a(i3)%z,a(iatm)%x,a(iatm)%y,a(iatm)%z)
        if (dist<0.5D0) then !The nitrogen is close to the local plane, regarding it as sp2
            atom_a(iatm)=12.32D0
            atom_b(iatm)=11.20D0
            atom_c(iatm)=1.34D0
        end if
    end if
    !Special case: N with four bonds, i.e. "GASPARM n4", make it carry +1 charge
    if (eleidx==7.and.nbond(iatm)==4) charge(iatm)=1D0
    !Special case: O only connected to sulfur, i.e. "GASPARM os"
    if (eleidx==8.and.nbond(iatm)==1) then
        if (a(bondlist(iatm,1))%index==16) charge(iatm)=-1D0
    end if
    !Special case, -COO, make each O has initial charge of -1 and C has +1
    if (eleidx==6.and.nbond(iatm)==3) then
		!Check if there are two terminal oxygens
		ncheck=0
		do itmp=1,3
			idx=bondlist(iatm,itmp)
			if (a(idx)%index==8.and.count(connmat(:,idx)/=0)==1) ncheck=ncheck+1
        end do
        if (ncheck==2) then
			charge(iatm)=1D0
			do itmp=1,3
				idx=bondlist(iatm,itmp)
				if (a(idx)%index==8) charge(idx)=-1D0
            end do
        end if
    end if
    
    write(*,"(i5,'(',a,')  numbond=',i2,'   a=',f8.3,'   b=',f8.3,'   c=',f8.3)") &
    iatm,ind2name(eleidx),nbond(iatm),atom_a(iatm),atom_b(iatm),atom_c(iatm)
    if (atom_a(iatm)+atom_b(iatm)+atom_c(iatm)==0) then
        write(*,*) "Error: Parameter is missing for this atom!"
        write(*,*) "Press ENTER button to exit"
        read(*,*)
        return
    end if
end do

!Special case: Assign initial charge for S according to the number of coordinates and connected =O atoms
do iatm=1,ncenter
    if (a(iatm)%index/=16) cycle
    noxy=0 !Count the number of connected =O atoms
    do jdx=1,nbond(iatm)
        jatm=bondlist(iatm,jdx)
        if (a(jatm)%index==8.and.nbond(jatm)==1) noxy=noxy+1
    end do
    if (nbond(iatm)==3.and.noxy==1) then !"GASPARM so"
        charge(iatm)=1D0
    else if (nbond(iatm)==4) then !"GASPARM so1,so2,so3,so4"
        charge(iatm)=noxy
    end if
end do

write(*,*)
inquire(file="PEOEinit.txt",exist=alive)
if (alive) then
	write(*,"(a)") " PEOEinit.txt has been found in current folder, read initial charges from it to override default ones? (y/n)"
    read(*,*) selectyn
    if (selectyn=='y'.or.selectyn=="Y") then
		open(10,file="PEOEinit.txt",status="old")
		nread=0
		do while(.true.)
			read(10,*,iostat=ierror) iatm,tmp
			if (ierror/=0) exit
			charge(iatm)=tmp
			nread=nread+1
		end do
		close(10)
		write(*,"(i8,a)") nread," initial charges have been loaded"
    end if
else
	write(*,"(a)") " Note: If you want to manually set initial charges, you can prepare PEOEinit.txt &
    &in current folder, see Section 3.9.17 of manual"
end if

write(*,*)
if (any(charge/=0)) then
	write(*,*) "Nonzero initial charges:"
	do iatm=1,ncenter
		if (charge(iatm)/=0) write(*,"(i5,'(',a,')  q=',f12.6)") iatm,ind2name(a(iatm)%index),charge(iatm)
	end do
else
	write(*,"(a)") " All initial charges are zero"
end if

!Calculate atom electronegativity at q=1 state
do iatm=1,ncenter
    if (a(iatm)%index==1) then !X(q=1) of hydrogen is special, as mentioned in right side of page 3220 of Tetrahedron, 36, 3219 (1980)
        elenegQ1(iatm) = 20.02D0
    else
        elenegQ1(iatm) = atom_a(iatm) + atom_b(iatm) + atom_c(iatm)
    end if
end do

fdamp=0.5D0
convcrit=0.0001D0 !This criterion is more strict than OpenBabel and Avogadro. It seems that their criteria are about 0.002
maxcyc=50
if (outmedinfo==0) write(*,"(/,a)") " Note: If you want to print atomic charges, amount of charge transfers and &
&atomic electronegativity in each cycle, set ""outmedinfo"" in settings.ini to 1"
write(*,*)
write(*,"(' Max cycles:',i3,'  Charge convergence criterion:',f8.5,'  Damping factor:',f6.3)") maxcyc,convcrit,fdamp
write(*,*)
do icyc=1,maxcyc
    write(*,"(' Cycle',i5)",advance="no") icyc
    
    !Calculate atom electronegativity
    do iatm=1,ncenter
        eleneg(iatm) = atom_a(iatm) + atom_b(iatm)*charge(iatm) + atom_c(iatm)*charge(iatm)**2
    end do
    
    !Calculate transfered charge
    delta_q=0
    do iatm=1,ncenter
        do jatm=1,ncenter
            if (connmat(iatm,jatm)/=0) then
                if (eleneg(jatm)>eleneg(iatm)) then
                    delta_q(iatm)=delta_q(iatm) + (eleneg(jatm)-eleneg(iatm))/elenegQ1(iatm)
                else
                    delta_q(iatm)=delta_q(iatm) + (eleneg(jatm)-eleneg(iatm))/elenegQ1(jatm)
                end if
            end if
        end do
    end do
    delta_q=delta_q*fdamp**icyc
    
    deltamax=maxval(abs(delta_q))
    write(*,"('    Maximum change of charges:',f12.6)") deltamax
    charge=charge+delta_q
    if (outmedinfo==1) then
        do iatm=1,ncenter
	        write(*,"(i6,'(',a,')  Δq=',f10.6,'  X=',f10.3,' eV  q=',f12.6)") iatm,ind2name(a(iatm)%index),delta_q(iatm),eleneg(iatm),charge(iatm)
        end do
    end if
    if (deltamax<convcrit) exit
end do
if (icyc==maxcyc+1) then
    write(*,*) "Error: The convergence is failed!"
    write(*,*) "Press ENTER button to return"
    read(*,*)
else
    write(*,"(' Convergence succeeded after',i4,' cycles')") icyc
    write(*,*)
    write(*,*) "   Atom        Charge"
    do iatm=1,ncenter
	    write(*,"(i6,'(',a,')',f14.8)") iatm,ind2name(a(iatm)%index),charge(iatm)
    end do
    write(*,"(/,a,f12.6)") " Total charge:",sum(charge(:))
	if (allocated(frag1)) then
		write(ides,"(/,' Fragment charge:',f14.8)") sum(charge(frag1))
	end if
    call outatmchg(10,charge(:))
end if

end subroutine




!!--------- Calculate Charge Equilibration (QEq) and EQEq atomic charges ---------
!! Reference: A. K. Rappe, W. A. Goddard III, J. Phys. Chem., 95, 3358-3363 (1991)
!! Parameters for elements beyond Table I (up to Lr, Z=103) use the generalized
!! Mulliken-Pauling (GMP) / UFF QEq parameter set (Rappe et al., JACS 114, 10024, 1992).
!! Two-center shielded Coulomb integrals J_AB(R) are evaluated analytically and exactly
!! over normalized valence ns Slater-type orbitals (STOs)
subroutine QEq
use defvar
use util
implicit real*8 (a-h,o-z)
integer nparm(nelesupp),eleidx(ncenter)
real*8 chiparm(nelesupp),Jparm(nelesupp),Rparm(nelesupp)
real*8 qminparm(nelesupp),qmaxparm(nelesupp)
real*8 chiparm_eq(nelesupp),Jparm_eq(nelesupp)
real*8 xyz_bohr(3,ncenter),qarr(ncenter),dipvec(3),cellv(3,3)
logical clamped(ncenter)
real*8 chgnet,flambda,jhh_scale,convcrit,chieq,dipnorm,tmpchg
integer iqeqimpl,ihydscf,ichgbound,maxcyc,ncyc,nclamped,ierr
integer isel,isel2,iatm,iele,ifound

write(*,*)
write(*,"(a)") " Citation of QEq method:  A. K. Rappe, W. A. Goddard III, J. Phys. Chem., 95, 3358-3363 (1991)"
write(*,"(a)") " Citation of EQEq method: C. E. Wilmer, K. C. Kim, R. Q. Snurr, J. Phys. Chem. Lett., 3, 2506-2511 (2012)"

!Determine default net charge from loaded file information if available
if (loadcharge/=-99) then
    chgnet=dble(loadcharge)
else if (nelec>0D0) then
    tmpchg=sum(a(:)%charge)-nelec
    if (abs(tmpchg-nint(tmpchg))<1D-3) then
        chgnet=dble(nint(tmpchg))
    else
        chgnet=tmpchg
    end if
else
    chgnet=0D0
end if

iqeqimpl=1 !1: Original QEq (1991); 2: QEq^HF (1991, eq. 24); 3: Gaussian =OldQEq
flambda=0.5D0
jhh_scale=1D0
ihydscf=1
ichgbound=1
convcrit=1D-6
maxcyc=200

call genQEqparm(1,nparm,chiparm,Jparm,Rparm,qminparm,qmaxparm)
call genEQeqparm(chiparm_eq,Jparm_eq)

do iatm=1,ncenter
    eleidx(iatm)=a(iatm)%index
    xyz_bohr(1,iatm)=a(iatm)%x
    xyz_bohr(2,iatm)=a(iatm)%y
    xyz_bohr(3,iatm)=a(iatm)%z
end do

QEqcyc: do while(.true.)
    write(*,*)
    call menutitle("Charge Equilibration (QEq / EQEq)",15,1)
    write(*,*) "-1 Return"
    write(*,"(a,f8.3)") "  0 Set net charge of system, current:",chgnet
    write(*,*) " 1 Start QEq calculation"
    if (iqeqimpl==1) then
        write(*,*) " 2 Choose QEq implementation, current: Original QEq (Rappe & Goddard, 1991)"
    else if (iqeqimpl==2) then
        write(*,*) " 2 Choose QEq implementation, current: QEq^HF (Rappe & Goddard, 1991, HF-fitted H)"
    else
        write(*,*) " 2 Choose QEq implementation, current: Gaussian =OldQEq (G09 Rev. C / G16 OldQEq style)"
    end if
    write(*,*) " 3 Start EQEq calculation (Wilmer, Kim & Snurr, 2012)"
    read(*,*) isel

    if (isel==-1) then
        return
    else if (isel==0) then
        write(*,*) "Input net charge of the system, e.g. 0 or -1"
        read(*,*) chgnet
    else if (isel==2) then
        write(*,*) "Select QEq implementation:"
        write(*,*) "1 Original QEq (Rappe & Goddard, J. Phys. Chem. 1991, 95, 3358) [Default]"
        write(*,*) "2 QEq^HF (Rappe & Goddard 1991, HF ESP-fitted H parameters, eq. 24)"
        write(*,*) "3 Gaussian =OldQEq (Rappe & Goddard 1991, G09 Rev. C / G16 OldQEq style)"
        read(*,*) isel2
        if (isel2==1) then
            iqeqimpl=1
            flambda=0.5D0
            jhh_scale=1D0
            call genQEqparm(1,nparm,chiparm,Jparm,Rparm,qminparm,qmaxparm)
        else if (isel2==2) then
            iqeqimpl=2
            flambda=0.5D0
            jhh_scale=1D0
            call genQEqparm(2,nparm,chiparm,Jparm,Rparm,qminparm,qmaxparm)
        else if (isel2==3) then
            iqeqimpl=3
            flambda=0.4913D0
            jhh_scale=1D0/1.0698D0
            call genQEqparm(1,nparm,chiparm,Jparm,Rparm,qminparm,qmaxparm)
        else
            write(*,*) "Error: Invalid choice! Keeping current implementation."
        end if
    else if (isel==1.or.isel==3) then
        !Verify all atoms have valid parameters
        ifound=1
        do iatm=1,ncenter
            iele=eleidx(iatm)
            if (iele<1.or.iele>nelesupp) then
                write(*,"(' Error: Atom',i6,'(',a2,') is not a supported element (index=',i4,')!')") &
                iatm,a(iatm)%name,iele
                ifound=0
                exit
            else if (isel==3) then
                if (Jparm_eq(iele)<=0D0) then
                    write(*,"(' Error: EQEq parameter for atom',i6,'(',a2,') is unavailable!')") &
                    iatm,a(iatm)%name
                    ifound=0
                    exit
                end if
            else if (nparm(iele)<=0.or.Jparm(iele)<=0D0.or.Rparm(iele)<=0D0) then
                write(*,"(' Error: QEq parameter for atom',i6,'(',a2,') is unavailable!')") &
                iatm,a(iatm)%name
                ifound=0
                exit
            end if
        end do
        if (ifound==0) cycle QEqcyc

        cellv(:,1)=cellv1(:)
        cellv(:,2)=cellv2(:)
        cellv(:,3)=cellv3(:)

        if (ifPBC==3) then
            write(*,"(/,a)") " 3D periodic boundary condition is enabled (Ewald summation)"
        else if (ifPBC==2) then
            write(*,"(/,a)") " 2D periodic boundary condition is enabled (2D-corrected Ewald summation)"
        else if (ifPBC==1) then
            write(*,"(/,a)") " 1D periodic boundary condition is enabled (1D periodic lattice summation)"
        end if
        if ((ifPBC==1.or.ifPBC==2).and.abs(chgnet)>1D-6) then
            write(*,"(a)") " Warning: Net charge is non-zero under 1D/2D PBC; periodic QEq/EQEq assumes neutral cells."
        end if

        if (isel==3) then
            write(*,*) "Calculating EQEq charges..."
            call calcEQeq_core(ncenter,eleidx,xyz_bohr,nelesupp,chiparm_eq,Jparm_eq,chgnet,&
            ifPBC,cellv,b2a,nthreads,qarr,chieq,ierr)
            ncyc=1
            clamped=.false.
            nclamped=0
        else
            write(*,*) "Calculating QEq charges..."
            call calcQEq_core(ncenter,eleidx,xyz_bohr,nelesupp,nparm,chiparm,Jparm,Rparm,&
            qminparm,qmaxparm,chgnet,flambda,jhh_scale,ihydscf,ichgbound,ifPBC,cellv,&
            maxcyc,convcrit,b2a,au2eV,nthreads,outmedinfo,qarr,chieq,ncyc,clamped,nclamped,ierr)
        end if

        if (ierr==1) then
            write(*,*) "Error: Total net charge lies outside feasible valence-shell charge bounds!"
            cycle QEqcyc
        else if (ierr==2) then
            write(*,*) "Error: Overlapping atoms detected (interatomic distance < 1E-6 Bohr)!"
            cycle QEqcyc
        else if (ierr==3) then
            write(*,*) "Error: Linear system solver (DGESV) failed (singular matrix)!"
            cycle QEqcyc
        else if (ierr==5) then
            write(*,*) "Error: Invalid or degenerate periodic cell vectors!"
            cycle QEqcyc
        else if (ierr==4) then
            write(*,"(' Warning: Hydrogen SCF did not fully converge within',i5,' cycles!')") maxcyc
        else
            if (ncyc>1) then
                write(*,"(' Hydrogen SCF converged after',i4,' cycles')") ncyc
            else
                write(*,*) "Solved directly in 1 step"
            end if
        end if

        if (nclamped>0) then
            write(*,"(' Note:',i5,' atom(s) reached valence-shell charge bounds (marked with *)')") nclamped
        end if

        write(*,*)
        if (isel==3) then
            write(*,*) "   Atom       EQEq charge"
        else
            write(*,*) "   Atom        QEq charge"
        end if
        do iatm=1,ncenter
            if (clamped(iatm)) then
                write(*,"(i6,'(',a2,')',f15.8,' *')") iatm,a(iatm)%name,qarr(iatm)
            else
                write(*,"(i6,'(',a2,')',f15.8)") iatm,a(iatm)%name,qarr(iatm)
            end if
        end do
        write(*,"(/,' Sum of atomic charges:',f14.8)") sum(qarr(:))
        write(*,"(' Equilibrated electronegativity:',f12.6,' eV')") chieq
        if (ifPBC==0.and.abs(chgnet)<1D-6) then
            dipvec(1)=sum(qarr(:)*xyz_bohr(1,:))
            dipvec(2)=sum(qarr(:)*xyz_bohr(2,:))
            dipvec(3)=sum(qarr(:)*xyz_bohr(3,:))
            dipnorm=sqrt(sum(dipvec(:)**2))*au2debye
            write(*,"(' Dipole moment (X/Y/Z):',3f10.4,' Debye   Total:',f10.4,' Debye')") &
            dipvec(:)*au2debye,dipnorm
        end if
        if (allocated(frag1)) then
            write(*,"(' Fragment charge:',f14.8)") sum(qarr(frag1))
        end if
        call outatmchg(10,qarr(:))
    end if
end do QEqcyc
end subroutine


!!---- Generate built-in QEq parameters (Z = 1..103)
!! iset=1: Original Rappe & Goddard QEq (J. Phys. Chem. 95, 3358, 1991; exptl H fit, eq. 22)
!! iset=2: Rappe & Goddard QEq^HF (HF ESP-fitted H parameters, eq. 24)
!! Elements beyond Table I use the Rappe-Goddard GMP/UFF parameter set through Lr (Z=103).
subroutine genQEqparm(iset,nparm,chiparm,Jparm,Rparm,qminparm,qmaxparm)
use defvar
implicit none
integer,intent(in) :: iset
integer,intent(out) :: nparm(nelesupp)
real*8,intent(out) :: chiparm(nelesupp),Jparm(nelesupp),Rparm(nelesupp)
real*8,intent(out) :: qminparm(nelesupp),qmaxparm(nelesupp)

integer,parameter :: n_init(103)=(/ &
    1,1,2,2,2,2,2,2,2,2,3,3,3,3,3,3,3,3, &
    4,4,4,4,4,4,4,4,4,4,4,4,4,4,4,4,4,4, &
    5,5,5,5,5,5,5,5,5,5,5,5,5,5,5,5,5,5, &
    6,6,6,6,6,6,6,6,6,6,6,6,6,6,6,6,6,6, &
    6,6,6,6,6,6,6,6,6,6,6,6,6,6,7,7,7,7, &
    7,7,7,7,7,7,7,7,7,7,7,7,7 /)

real*8,parameter :: chi_init(103)=(/ &
    4.5280D0, 9.6600D0, 3.0060D0, 4.8770D0, 5.1100D0, 5.3430D0, 6.8990D0, 8.7410D0, &
   10.8740D0,11.0400D0, 2.8430D0, 3.9510D0, 4.0600D0, 4.1680D0, 5.4630D0, 6.9280D0, &
    8.5640D0, 9.4650D0, 2.4210D0, 3.2310D0, 3.3950D0, 3.4700D0, 3.6500D0, 3.4150D0, &
    3.3250D0, 3.7600D0, 4.1050D0, 4.4650D0, 4.2000D0, 5.1060D0, 3.6410D0, 4.0510D0, &
    5.1880D0, 6.4280D0, 7.7900D0, 8.5050D0, 2.3310D0, 3.0240D0, 3.8300D0, 3.4000D0, &
    3.5500D0, 3.4650D0, 3.2900D0, 3.5750D0, 3.9750D0, 4.3200D0, 4.4360D0, 5.0340D0, &
    3.5060D0, 3.9870D0, 4.8990D0, 5.8160D0, 6.8220D0, 7.5950D0, 2.1830D0, 2.8140D0, &
    2.8355D0, 2.7740D0, 2.8580D0, 2.8685D0, 2.8810D0, 2.9115D0, 2.8785D0, 3.1665D0, &
    3.0180D0, 3.0555D0, 3.1270D0, 3.1865D0, 3.2514D0, 3.2889D0, 2.9629D0, 3.7000D0, &
    5.1000D0, 4.6300D0, 3.9600D0, 5.1400D0, 5.0000D0, 4.7900D0, 4.8940D0, 6.2700D0, &
    3.2000D0, 3.9000D0, 4.6900D0, 4.2100D0, 4.7500D0, 5.3700D0, 2.0000D0, 2.8430D0, &
    2.8350D0, 3.1750D0, 2.9850D0, 3.3410D0, 3.5490D0, 3.2430D0, 2.9895D0, 2.8315D0, &
    3.1935D0, 3.1970D0, 3.3330D0, 3.4000D0, 3.4700D0, 3.4750D0, 3.5000D0 /)

real*8,parameter :: J_init(103)=(/ &
   13.8904D0,29.8400D0, 4.7720D0, 8.8860D0, 9.5000D0,10.1260D0,11.7600D0,13.3640D0, &
   14.9480D0,21.1000D0, 4.5920D0, 7.3860D0, 7.1800D0, 6.9740D0, 8.0000D0, 8.9720D0, &
    9.8920D0,12.7100D0, 3.8400D0, 5.7600D0, 6.1600D0, 6.7600D0, 6.8200D0, 7.7300D0, &
    8.2100D0, 8.2800D0, 8.3500D0, 8.4100D0, 8.4400D0, 8.5700D0, 6.3200D0, 6.8760D0, &
    7.6180D0, 8.2620D0, 8.8500D0,11.4300D0, 3.6920D0, 4.8800D0, 5.6200D0, 7.1000D0, &
    6.7600D0, 7.5100D0, 7.9800D0, 8.0300D0, 8.0100D0, 8.0000D0, 6.2680D0, 7.9140D0, &
    5.7920D0, 6.2480D0, 6.6840D0, 7.0520D0, 7.5240D0, 9.9500D0, 3.4220D0, 4.7920D0, &
    5.4830D0, 5.3840D0, 5.1280D0, 5.2410D0, 5.3460D0, 5.4390D0, 5.5750D0, 5.9490D0, &
    5.6680D0, 5.7430D0, 5.7820D0, 5.8290D0, 5.8658D0, 5.9300D0, 4.9258D0, 6.8000D0, &
    5.7000D0, 6.6200D0, 7.8400D0, 7.2600D0, 8.0000D0, 8.8600D0, 5.1720D0, 8.3200D0, &
    5.8000D0, 7.0600D0, 7.4800D0, 8.4200D0, 9.5000D0,10.7400D0, 4.0000D0, 4.8680D0, &
    5.6700D0, 5.8100D0, 5.8100D0, 5.7060D0, 5.4340D0, 5.6380D0, 6.0070D0, 6.3790D0, &
    6.0710D0, 6.2020D0, 6.1780D0, 6.2000D0, 6.2200D0, 6.3500D0, 6.4000D0 /)

real*8,parameter :: R_init(103)=(/ &
    0.371D0, 1.300D0, 1.557D0, 1.240D0, 0.822D0, 0.759D0, 0.715D0, 0.669D0, &
    0.706D0, 1.768D0, 2.085D0, 1.500D0, 1.201D0, 1.176D0, 1.102D0, 1.047D0, &
    0.994D0, 2.108D0, 2.586D0, 2.000D0, 1.750D0, 1.607D0, 1.470D0, 1.402D0, &
    1.533D0, 1.393D0, 1.406D0, 1.398D0, 1.434D0, 1.400D0, 1.211D0, 1.189D0, &
    1.204D0, 1.224D0, 1.141D0, 2.270D0, 2.770D0, 2.415D0, 1.998D0, 1.758D0, &
    1.603D0, 1.530D0, 1.500D0, 1.500D0, 1.509D0, 1.544D0, 1.622D0, 1.600D0, &
    1.404D0, 1.354D0, 1.404D0, 1.380D0, 1.333D0, 2.459D0, 2.984D0, 2.442D0, &
    2.071D0, 1.925D0, 2.007D0, 2.007D0, 2.000D0, 1.978D0, 2.227D0, 1.968D0, &
    1.954D0, 1.934D0, 1.925D0, 1.915D0, 2.000D0, 2.158D0, 1.896D0, 1.759D0, &
    1.605D0, 1.538D0, 1.600D0, 1.700D0, 1.866D0, 1.557D0, 1.618D0, 1.600D0, &
    1.530D0, 1.444D0, 1.514D0, 1.480D0, 1.470D0, 2.200D0, 2.300D0, 2.200D0, &
    2.108D0, 2.018D0, 1.800D0, 1.713D0, 1.800D0, 1.840D0, 1.942D0, 1.900D0, &
    1.900D0, 1.900D0, 1.900D0, 1.900D0, 1.900D0, 1.900D0, 1.900D0 /)

real*8,parameter :: qmin_init(103)=(/ &
   -1D0, 0D0,-7D0,-6D0,-5D0,-4D0,-3D0,-2D0,-1D0, 0D0,-7D0,-6D0,-5D0,-4D0,-3D0,-2D0, &
   -1D0, 0D0,-7D0,-6D0,-15D0,-14D0,-13D0,-12D0,-11D0,-10D0,-9D0,-8D0,-7D0,-6D0,-5D0,-4D0, &
   -3D0,-2D0,-1D0, 0D0,-7D0,-6D0,-15D0,-14D0,-13D0,-12D0,-11D0,-10D0,-9D0,-8D0,-7D0,-6D0, &
   -5D0,-4D0,-3D0,-2D0,-1D0, 0D0,-7D0,-6D0,-14D0,-14D0,-14D0,-14D0,-14D0,-14D0,-14D0,-14D0, &
  -14D0,-14D0,-14D0,-14D0,-14D0,-14D0,-14D0,-14D0,-13D0,-12D0,-11D0,-10D0,-9D0,-8D0,-7D0,-6D0, &
   -5D0,-4D0,-3D0,-2D0,-1D0, 0D0,-7D0,-6D0,-14D0,-14D0,-14D0,-14D0,-14D0,-14D0,-14D0,-14D0, &
  -14D0,-14D0,-14D0,-14D0,-14D0,-14D0,-14D0 /)

real*8,parameter :: qmax_init(103)=(/ &
    1D0, 2D0, 1D0, 2D0, 3D0, 4D0, 5D0, 6D0, 7D0, 8D0, 1D0, 2D0, 3D0, 4D0, 5D0, 6D0, &
    7D0, 8D0, 1D0, 2D0, 3D0, 4D0, 5D0, 6D0, 7D0, 8D0, 9D0,10D0,11D0,12D0, 3D0, 4D0, &
    5D0, 6D0, 7D0, 8D0, 1D0, 2D0, 3D0, 4D0, 5D0, 6D0, 7D0, 8D0, 9D0,10D0,11D0,12D0, &
    3D0, 4D0, 5D0, 6D0, 7D0, 8D0, 1D0, 2D0, 6D0, 6D0, 6D0, 6D0, 6D0, 6D0, 6D0, 6D0, &
    6D0, 6D0, 6D0, 6D0, 6D0, 6D0, 6D0, 4D0, 5D0, 6D0, 7D0, 8D0, 9D0,10D0,11D0,12D0, &
    3D0, 4D0, 5D0, 6D0, 7D0, 8D0, 1D0, 2D0, 6D0, 6D0, 6D0, 6D0, 6D0, 6D0, 6D0, 6D0, &
    6D0, 6D0, 6D0, 6D0, 6D0, 6D0, 6D0 /)

nparm=0
chiparm=0D0
Jparm=-1D0
Rparm=-1D0
qminparm=-14D0
qmaxparm=14D0

nparm(1:103)=n_init(1:103)
chiparm(1:103)=chi_init(1:103)
Jparm(1:103)=J_init(1:103)
Rparm(1:103)=R_init(1:103)
qminparm(1:103)=qmin_init(1:103)
qmaxparm(1:103)=qmax_init(1:103)

if (iset==2) then !QEq^HF: Hydrogen parameters fitted to HF ESP charges, eq. (24)
    chiparm(1)=4.7174D0
    Jparm(1)=13.4725D0
end if
end subroutine


!!---- Generate built-in EQEq parameters (Z = 1..84) from Wilmer, Kim & Snurr (2012)
!! Uses experimental electron affinities (Andersen 1999) and ionization potentials (Moore 1970)
!! expanded around oxidation charge centers cc_init, with fitted H electron affinity hI0 = -2.0 eV.
subroutine genEQeqparm(chiparm,Jparm)
use defvar
implicit none
real*8,intent(out) :: chiparm(nelesupp),Jparm(nelesupp)

integer i
integer,parameter :: cc_init(84)=(/ &
     0, 0, 1, 2, 0, 0, 0, 0, 0, 0, 1, 2, 3, 0, &
     0, 0, 0, 0, 1, 2, 3, 4, 4, 3, 2, 2, 2, 2, &
     2, 2, 3, 0, 0, 0, 0, 0, 1, 2, 3, 4, 4, 4, &
     2, 2, 2, 2, 1, 2, 3, 2, 0, 0, 0, 0, 1, 1, &
     2, 3, 3, 1, 1, 1, 1, 1, 1, 1, 1, 1, 2, 2, &
     1, 3, 0, 0, 0, 0, 0, 1, 1, 1, 1, 2, 3, 0 /)
real*8,parameter :: Ic_init(84)=(/ &
    -2.00000D0,  0.00000D0,  5.39200D0, 18.21100D0,  0.27972D0,  1.26212D0, -0.07000D0, &
     1.46111D0,  3.40119D0,  0.00000D0,  5.13900D0, 15.03500D0, 28.44700D0,  1.38952D0, &
     0.74650D0,  2.07710D0,  3.61272D0,  0.00000D0,  4.34100D0, 11.87100D0, 24.76000D0, &
    43.26600D0, 46.70700D0, 30.96000D0, 15.64000D0, 16.18000D0, 17.06000D0, 18.16800D0, &
    20.29200D0, 17.96400D0, 30.71000D0,  1.23271D0,  0.81400D0,  2.02070D0,  3.36359D0, &
     0.00000D0,  4.17700D0, 11.03000D0, 20.52000D0, 34.34000D0, 38.30000D0, 46.40000D0, &
    15.26000D0, 16.76000D0, 18.08000D0, 19.43000D0,  7.57600D0, 16.90800D0, 28.03000D0, &
    14.63200D0,  1.04740D0,  1.97088D0,  3.05904D0,  0.00000D0,  3.89400D0,  5.21200D0, &
    11.06000D0, 20.20000D0, 21.62000D0,  5.49000D0,  5.55000D0,  5.63000D0,  5.67000D0, &
     6.14000D0,  5.85000D0,  5.93000D0,  6.02000D0,  6.10000D0, 12.05000D0, 12.17000D0, &
     5.42600D0, 23.30000D0,  0.32200D0,  0.81500D0,  0.01500D0,  1.07780D0,  1.56436D0, &
     9.00000D0,  9.22500D0, 10.43700D0,  6.10800D0, 15.03200D0, 25.56000D0,  1.90000D0 /)
real*8,parameter :: Ic1_init(84)=(/ &
    13.59800D0, 24.58700D0, 75.63800D0,153.89300D0,  8.29800D0, 11.26000D0, 14.53400D0, &
    13.61800D0, 17.42200D0, 21.56400D0, 47.28600D0, 80.14300D0,119.99000D0,  8.15100D0, &
    10.45800D0, 10.36000D0, 12.96700D0, 15.75900D0, 31.62500D0, 50.90800D0, 73.47000D0, &
    99.22000D0, 65.23000D0, 49.10000D0, 33.66700D0, 30.65100D0, 33.50000D0, 35.17000D0, &
    36.83000D0, 39.72200D0, 64.00000D0,  7.89900D0,  9.81000D0,  9.75200D0, 11.81400D0, &
    13.99900D0, 27.28000D0, 43.60000D0, 61.80000D0, 81.50000D0, 50.55000D0, 61.20000D0, &
    29.54000D0, 28.47000D0, 31.06000D0, 32.93000D0, 21.49000D0, 37.48000D0, 54.00000D0, &
    30.50200D0,  8.64100D0,  9.00900D0, 10.45100D0, 12.13000D0, 25.10000D0, 10.00400D0, &
    19.17500D0, 36.72000D0, 38.95000D0, 10.72000D0, 10.90000D0, 11.07000D0, 11.25000D0, &
    12.10000D0, 11.52000D0, 11.67000D0, 11.80000D0, 11.93000D0, 23.71000D0, 25.20000D0, &
    13.90000D0, 33.30000D0,  7.89000D0,  7.98000D0,  7.88000D0,  8.70000D0,  9.10000D0, &
    18.56300D0, 20.50000D0, 18.75600D0, 20.42800D0, 31.93700D0, 45.30000D0,  8.42000D0 /)

chiparm=0D0
Jparm=-1D0
do i=1,84
    Jparm(i)=Ic1_init(i)-Ic_init(i)
    chiparm(i)=0.5D0*(Ic1_init(i)+Ic_init(i))-dble(cc_init(i))*Jparm(i)
end do
end subroutine


!!---- Core computational engine for Charge Equilibration (QEq)
!! Supports isolated (ifpbc_in=0) and 1D/2D/3D periodic systems (ifpbc_in=1,2,3).
!! ierr=0: success; 1: infeasible charge bounds; 2: overlapping atoms;
!!      3: singular linear system; 4: hydrogen SCF did not converge;
!!      5: invalid or degenerate periodic cell vectors
subroutine calcQEq_core(natm,eleidx,xyz_bohr,maxele,nparm,chiparm,Jparm,Rparm,&
qminparm,qmaxparm,chgnet,flambda,jhh_scale,ihydscf,ichgbound,ifpbc_in,cellv,&
maxcyc,convcrit,b2a_val,au2eV_val,nthr,ioutmed,qarr,chieq,ncyc,clamped,nclamped,ierr)
implicit none
integer,intent(in) :: natm,maxele,ihydscf,ichgbound,ifpbc_in,maxcyc,nthr,ioutmed
integer,intent(in) :: eleidx(natm),nparm(maxele)
real*8,intent(in) :: xyz_bohr(3,natm),cellv(3,3)
real*8,intent(in) :: chiparm(maxele),Jparm(maxele),Rparm(maxele)
real*8,intent(in) :: qminparm(maxele),qmaxparm(maxele)
real*8,intent(in) :: chgnet,flambda,jhh_scale,convcrit,b2a_val,au2eV_val
real*8,intent(out) :: qarr(natm),chieq
integer,intent(out) :: ncyc,nclamped,ierr
logical,intent(out) :: clamped(natm)

real*8,external :: J_slater_ns,qeq_pbc_dJ_sto,qeq_pbc3d_Jpair
integer i,j,icyc,iele,nhyd,isolerr,noverlap
integer atmn(natm)
real*8 atmchi(natm),atmJ0(natm),atmJ_self0(natm),atmz0(natm),atmz(natm),atmr2(natm)
real*8 atmqmin(natm),atmqmax(natm)
real*8 qold(natm),qnew(natm),dq(natm),prev_dq(natm)
real*8,allocatable :: rmat(:,:),Jmat(:,:),J_LR(:,:),sfrac(:,:)
real*8 cellv_eff(3,3),Hinv(3,3),hperp(3),a1(3),a2(3),c12(3),c23(3),z_axis(3),u1(3)
real*8 b1(3),b2(3),b3(3),d0(3),ds(3),rij(3)
real*8 vol,rdist,val,qheff,zheff,deltamax,prevdelta,fdamp,area,zmin,zmax,zval,Lz
real*8 rcut_ewald,rcut_cap,dJval,alen,al2,al3
real*8,parameter :: twopi=6.28318530717958647692D0
logical do_scf

ierr=0
ncyc=0
nclamped=0
clamped=.false.
qarr=0D0
chieq=0D0

!Assign per-atom parameters
nhyd=0
do i=1,natm
    iele=eleidx(i)
    atmn(i)=nparm(iele)
    atmchi(i)=chiparm(iele)
    atmJ0(i)=Jparm(iele)
    if (iele==1) then
        atmJ_self0(i)=atmJ0(i)*jhh_scale
        nhyd=nhyd+1
    else
        atmJ_self0(i)=atmJ0(i)
    end if
    atmz0(i)=flambda*dble(2*atmn(i)+1)/(2D0*Rparm(iele)/b2a_val)
    atmz(i)=atmz0(i)
    atmr2(i)=dble((2*atmn(i)+1)*(2*atmn(i)+2))/(4D0*atmz(i)*atmz(i))
    atmqmin(i)=qminparm(iele)
    atmqmax(i)=qmaxparm(iele)
end do

if (ichgbound==1) then
    if (chgnet<sum(atmqmin)-1D-8.or.chgnet>sum(atmqmax)+1D-8) then
        ierr=1
        return
    end if
end if

do_scf=(ihydscf==1.and.nhyd>0)

if (ifpbc_in==0) then
    !Single atom non-periodic trivial case
    if (natm==1) then
        qarr(1)=chgnet
        if (eleidx(1)==1.and.ihydscf==1) then
            qheff=min(max(qarr(1),-1D0),1D0)
            zheff=max(atmz0(1)+qheff,0.05D0)
            chieq=atmchi(1)+atmJ_self0(1)*(zheff/atmz0(1))*qarr(1)
        else
            chieq=atmchi(1)+atmJ_self0(1)*qarr(1)
        end if
        ncyc=1
        return
    end if

    allocate(rmat(natm,natm),Jmat(natm,natm))
    rmat=0D0
    Jmat=0D0

    !Compute interatomic distance matrix (Bohr)
    do i=1,natm
        do j=i+1,natm
            rdist=sqrt((xyz_bohr(1,i)-xyz_bohr(1,j))**2+&
                       (xyz_bohr(2,i)-xyz_bohr(2,j))**2+&
                       (xyz_bohr(3,i)-xyz_bohr(3,j))**2)
            if (rdist<1D-6) then
                deallocate(rmat,Jmat)
                ierr=2
                return
            end if
            rmat(i,j)=rdist
            rmat(j,i)=rdist
        end do
    end do

    !Precompute diagonal and initial off-diagonal Coulomb integrals J_AB (eV)
    do i=1,natm
        Jmat(i,i)=atmJ_self0(i)
    end do

    !$OMP parallel do shared(Jmat,rmat,atmn,atmz,natm,au2eV_val) private(i,j,val) schedule(dynamic) num_threads(nthr)
    do i=1,natm-1
        do j=i+1,natm
            val=J_slater_ns(atmn(i),atmz(i),atmn(j),atmz(j),rmat(i,j))*au2eV_val
            Jmat(i,j)=val
            Jmat(j,i)=val
        end do
    end do
    !$OMP end parallel do
else
    !Periodic system (ifpbc_in = 1, 2, or 3): build long-range 1/R lattice matrix + short-range STO shielding
    allocate(J_LR(natm,natm),Jmat(natm,natm))
    J_LR=0D0
    Jmat=0D0
    cellv_eff=0D0
    Hinv=0D0
    hperp=1D0
    u1=0D0
    vol=1D0
    b1=0D0
    b2=0D0
    b3=0D0

    if (ifpbc_in==3) then
        cellv_eff=cellv
        z_axis=0D0
        call build_qeq_ewald3d(natm,xyz_bohr,cellv_eff,.false.,z_axis,nthr,J_LR,rcut_ewald,Hinv,hperp,ierr)
    else if (ifpbc_in==2) then
        a1=cellv(:,1)
        a2=cellv(:,2)
        c12(1)=a1(2)*a2(3)-a1(3)*a2(2)
        c12(2)=a1(3)*a2(1)-a1(1)*a2(3)
        c12(3)=a1(1)*a2(2)-a1(2)*a2(1)
        area=sqrt(sum(c12**2))
        if (area<1D-8) then
            deallocate(J_LR,Jmat)
            ierr=5
            return
        end if
        z_axis=c12/area
        zmin=dot_product(xyz_bohr(:,1),z_axis)
        zmax=zmin
        do i=2,natm
            zval=dot_product(xyz_bohr(:,i),z_axis)
            if (zval<zmin) zmin=zval
            if (zval>zmax) zmax=zval
        end do
        al2=sqrt(sum(a1**2))
        al3=sqrt(sum(a2**2))
        Lz=max(3D0*(zmax-zmin)+40D0,3D0*max(al2,al3))
        cellv_eff(:,1)=a1
        cellv_eff(:,2)=a2
        cellv_eff(:,3)=Lz*z_axis
        call build_qeq_ewald3d(natm,xyz_bohr,cellv_eff,.true.,z_axis,nthr,J_LR,rcut_ewald,Hinv,hperp,ierr)
    else if (ifpbc_in==1) then
        cellv_eff(:,1)=cellv(:,1)
        alen=sqrt(sum(cellv(:,1)**2))
        if (alen<1D-6) then
            deallocate(J_LR,Jmat)
            ierr=5
            return
        end if
        hperp(1)=alen
        u1=cellv(:,1)/alen
        call build_qeq_pbc1d(natm,xyz_bohr,cellv(:,1),nthr,J_LR,ierr)
        rcut_ewald=40D0
    else
        deallocate(J_LR,Jmat)
        ierr=5
        return
    end if

    if (ierr/=0) then
        deallocate(J_LR,Jmat)
        return
    end if

    J_LR=J_LR*au2eV_val
    if (ifpbc_in==3) then
        b1=twopi*Hinv(1,:)
        b2=twopi*Hinv(2,:)
        b3=twopi*Hinv(3,:)
        c23(1)=cellv_eff(2,2)*cellv_eff(3,3)-cellv_eff(3,2)*cellv_eff(2,3)
        c23(2)=cellv_eff(3,2)*cellv_eff(1,3)-cellv_eff(1,2)*cellv_eff(3,3)
        c23(3)=cellv_eff(1,2)*cellv_eff(2,3)-cellv_eff(2,2)*cellv_eff(1,3)
        vol=abs(dot_product(cellv_eff(:,1),c23))
        rcut_cap=max(80D0,2D0*rcut_ewald)
    else if (ifpbc_in==2) then
        rcut_cap=max(400D0,2D0*rcut_ewald)
    else
        rcut_cap=1000D0
    end if

    if (ifpbc_in>=2) then
        allocate(sfrac(3,natm))
        do i=1,natm
            sfrac(:,i)=matmul(Hinv,xyz_bohr(:,i))
        end do
    end if

    !Verify no same-atom periodic images overlap and compute initial full Coulomb matrix Jmat (eV)
    noverlap=0
    !$OMP parallel do shared(Jmat,J_LR,cellv_eff,b1,b2,b3,vol,hperp,sfrac,xyz_bohr,u1,atmn,atmz,atmr2,&
    !$OMP atmJ_self0,natm,ifpbc_in,au2eV_val,rcut_cap) private(i,j,d0,ds,rij,dJval) reduction(+:noverlap) &
    !$OMP schedule(dynamic) num_threads(nthr)
    do i=1,natm
        do j=i,natm
            if (i==j) then
                d0=0D0
                if (hperp(1)<1D-6.and.ifpbc_in==1) noverlap=noverlap+1
                if (ifpbc_in==3) then
                    dJval=qeq_pbc3d_Jpair(cellv_eff(:,1),cellv_eff(:,2),cellv_eff(:,3),b1,b2,b3,hperp,vol,&
                    d0,.true.,atmn(i),atmz(i),atmr2(i),atmn(i),atmz(i),atmr2(i),J_LR(i,i),au2eV_val)
                    Jmat(i,i)=atmJ_self0(i)+dJval
                else
                    dJval=qeq_pbc_dJ_sto(ifpbc_in,cellv_eff(:,1),cellv_eff(:,2),cellv_eff(:,3),hperp,&
                    d0,.true.,atmn(i),atmz(i),atmn(i),atmz(i),rcut_cap)*au2eV_val
                    Jmat(i,i)=atmJ_self0(i)+J_LR(i,i)+dJval
                end if
            else
                if (ifpbc_in>=2) then
                    ds=sfrac(:,j)-sfrac(:,i)
                    ds(1)=ds(1)-dble(nint(ds(1)))
                    ds(2)=ds(2)-dble(nint(ds(2)))
                    if (ifpbc_in==3) ds(3)=ds(3)-dble(nint(ds(3)))
                    d0=ds(1)*cellv_eff(:,1)+ds(2)*cellv_eff(:,2)+ds(3)*cellv_eff(:,3)
                else
                    rij=xyz_bohr(:,j)-xyz_bohr(:,i)
                    d0=rij-dble(nint(dot_product(rij,u1)/hperp(1)))*cellv_eff(:,1)
                end if
                if (ifpbc_in==3) then
                    dJval=qeq_pbc3d_Jpair(cellv_eff(:,1),cellv_eff(:,2),cellv_eff(:,3),b1,b2,b3,hperp,vol,&
                    d0,.false.,atmn(i),atmz(i),atmr2(i),atmn(j),atmz(j),atmr2(j),J_LR(i,j),au2eV_val)
                    Jmat(i,j)=dJval
                else
                    dJval=qeq_pbc_dJ_sto(ifpbc_in,cellv_eff(:,1),cellv_eff(:,2),cellv_eff(:,3),hperp,&
                    d0,.false.,atmn(i),atmz(i),atmn(j),atmz(j),rcut_cap)*au2eV_val
                    Jmat(i,j)=J_LR(i,j)+dJval
                end if
                Jmat(j,i)=Jmat(i,j)
            end if
        end do
    end do
    !$OMP end parallel do
    if (noverlap>0) then
        if (allocated(sfrac)) deallocate(sfrac)
        deallocate(J_LR,Jmat)
        ierr=2
        return
    end if
end if

if (.not.do_scf) then
    call solve_QEq_system(natm,Jmat,atmchi,atmqmin,atmqmax,chgnet,ichgbound,&
    qarr,chieq,clamped,nclamped,isolerr)
    if (isolerr/=0) then
        ierr=3
    else
        ncyc=1
    end if
    if (allocated(rmat)) deallocate(rmat)
    if (allocated(J_LR)) deallocate(J_LR)
    if (allocated(sfrac)) deallocate(sfrac)
    deallocate(Jmat)
    return
end if

!Self-consistent iteration for charge-dependent hydrogen parameters (eqs. 20-21)
qarr=0D0
prev_dq=0D0
fdamp=0.5D0
prevdelta=1D99

do icyc=1,maxcyc
    qold=qarr
    if (icyc>1) then
        do i=1,natm
            if (eleidx(i)==1) then
                qheff=min(max(qarr(i),-1D0),1D0)
                zheff=max(atmz0(i)+qheff,0.05D0)
                atmz(i)=zheff
                atmr2(i)=dble((2*atmn(i)+1)*(2*atmn(i)+2))/(4D0*zheff*zheff)
                if (ifpbc_in==0) then
                    Jmat(i,i)=atmJ_self0(i)*(zheff/atmz0(i))
                end if
            end if
        end do

        if (ifpbc_in==0) then
            !Only recompute off-diagonal integrals involving at least one hydrogen atom
            !$OMP parallel do shared(Jmat,rmat,eleidx,atmn,atmz,natm,au2eV_val) private(i,j,val) schedule(dynamic) num_threads(nthr)
            do i=1,natm-1
                do j=i+1,natm
                    if (eleidx(i)==1.or.eleidx(j)==1) then
                        val=J_slater_ns(atmn(i),atmz(i),atmn(j),atmz(j),rmat(i,j))*au2eV_val
                        Jmat(i,j)=val
                        Jmat(j,i)=val
                    end if
                end do
            end do
            !$OMP end parallel do
        else
            !Recompute periodic STO shielding only for pairs involving at least one H atom
            !$OMP parallel do shared(Jmat,J_LR,cellv_eff,b1,b2,b3,vol,hperp,sfrac,xyz_bohr,u1,eleidx,atmn,&
            !$OMP atmz,atmr2,atmz0,atmJ_self0,natm,ifpbc_in,au2eV_val,rcut_cap) private(i,j,d0,ds,rij,dJval) &
            !$OMP schedule(dynamic) num_threads(nthr)
            do i=1,natm
                do j=i,natm
                    if (eleidx(i)/=1.and.eleidx(j)/=1) cycle
                    if (i==j) then
                        d0=0D0
                        if (ifpbc_in==3) then
                            dJval=qeq_pbc3d_Jpair(cellv_eff(:,1),cellv_eff(:,2),cellv_eff(:,3),b1,b2,b3,&
                            hperp,vol,d0,.true.,atmn(i),atmz(i),atmr2(i),atmn(i),atmz(i),atmr2(i),&
                            J_LR(i,i),au2eV_val)
                            Jmat(i,i)=atmJ_self0(i)*(atmz(i)/atmz0(i))+dJval
                        else
                            dJval=qeq_pbc_dJ_sto(ifpbc_in,cellv_eff(:,1),cellv_eff(:,2),cellv_eff(:,3),hperp,&
                            d0,.true.,atmn(i),atmz(i),atmn(i),atmz(i),rcut_cap)*au2eV_val
                            Jmat(i,i)=atmJ_self0(i)*(atmz(i)/atmz0(i))+J_LR(i,i)+dJval
                        end if
                    else
                        if (ifpbc_in>=2) then
                            ds=sfrac(:,j)-sfrac(:,i)
                            ds(1)=ds(1)-dble(nint(ds(1)))
                            ds(2)=ds(2)-dble(nint(ds(2)))
                            if (ifpbc_in==3) ds(3)=ds(3)-dble(nint(ds(3)))
                            d0=ds(1)*cellv_eff(:,1)+ds(2)*cellv_eff(:,2)+ds(3)*cellv_eff(:,3)
                        else
                            rij=xyz_bohr(:,j)-xyz_bohr(:,i)
                            d0=rij-dble(nint(dot_product(rij,u1)/hperp(1)))*cellv_eff(:,1)
                        end if
                        if (ifpbc_in==3) then
                            dJval=qeq_pbc3d_Jpair(cellv_eff(:,1),cellv_eff(:,2),cellv_eff(:,3),b1,b2,b3,&
                            hperp,vol,d0,.false.,atmn(i),atmz(i),atmr2(i),atmn(j),atmz(j),atmr2(j),&
                            J_LR(i,j),au2eV_val)
                            Jmat(i,j)=dJval
                        else
                            dJval=qeq_pbc_dJ_sto(ifpbc_in,cellv_eff(:,1),cellv_eff(:,2),cellv_eff(:,3),hperp,&
                            d0,.false.,atmn(i),atmz(i),atmn(j),atmz(j),rcut_cap)*au2eV_val
                            Jmat(i,j)=J_LR(i,j)+dJval
                        end if
                        Jmat(j,i)=Jmat(i,j)
                    end if
                end do
            end do
            !$OMP end parallel do
        end if
    end if

    call solve_QEq_system(natm,Jmat,atmchi,atmqmin,atmqmax,chgnet,ichgbound,&
    qnew,chieq,clamped,nclamped,isolerr)
    if (isolerr/=0) then
        ierr=3
        if (allocated(rmat)) deallocate(rmat)
        if (allocated(J_LR)) deallocate(J_LR)
        if (allocated(sfrac)) deallocate(sfrac)
        deallocate(Jmat)
        return
    end if

    dq=qnew-qold
    deltamax=maxval(abs(dq))
    if (ioutmed==1) then
        write(*,"(' QEq SCF cycle',i4,'   Max |dQ|:',f12.8,'   damp:',f6.3,'   chi_eq:',f10.5,' eV')") &
        icyc,deltamax,fdamp,chieq
    end if

    if (deltamax<convcrit) then
        qarr=qnew
        ncyc=icyc
        if (allocated(rmat)) deallocate(rmat)
        if (allocated(J_LR)) deallocate(J_LR)
        if (allocated(sfrac)) deallocate(sfrac)
        deallocate(Jmat)
        return
    end if

    if (icyc>1) then
        if (dot_product(dq,prev_dq)<0D0) then
            fdamp=max(0.02D0,fdamp*0.5D0)
        else if (deltamax>prevdelta*1.001D0) then
            fdamp=max(0.10D0,fdamp*0.75D0)
        else if (deltamax<prevdelta) then
            fdamp=min(0.95D0,fdamp*1.2D0)
        end if
    end if
    prev_dq=dq
    prevdelta=deltamax

    qarr=(1D0-fdamp)*qold+fdamp*qnew
end do

ncyc=maxcyc
ierr=4
if (allocated(rmat)) deallocate(rmat)
if (allocated(J_LR)) deallocate(J_LR)
if (allocated(sfrac)) deallocate(sfrac)
deallocate(Jmat)
end subroutine


!!---- Core computational engine for Extended Charge Equilibration (EQEq)
!! Implements Wilmer, Kim & Snurr (J. Phys. Chem. Lett. 3, 2506, 2012) for 0D and 1D/2D/3D PBC.
subroutine calcEQeq_core(natm,eleidx,xyz_bohr,maxele,chiparm,Jparm,chgnet,ifpbc_in,cellv,&
b2a_val,nthr,qarr,chieq,ierr)
implicit none
integer,intent(in) :: natm,maxele,ifpbc_in,nthr
integer,intent(in) :: eleidx(natm)
real*8,intent(in) :: xyz_bohr(3,natm),chiparm(maxele),Jparm(maxele),chgnet,cellv(3,3),b2a_val
real*8,intent(out) :: qarr(natm),chieq
integer,intent(out) :: ierr

real*8,external :: eqeq_pbc_ovlp
real*8,parameter :: k_eqeq=14.4D0,lam_eqeq=1.2D0
integer i,j,nclamped,isolerr,noverlap
real*8 atmchi(natm),atmJ(natm),atmqmin(natm),atmqmax(natm)
real*8,allocatable :: Jmat(:,:),J_LR(:,:),sfrac(:,:)
real*8 cellv_eff(3,3),Hinv(3,3),hperp(3),a1(3),a2(3),c12(3),z_axis(3),u1(3),d0(3),ds(3),rij(3)
real*8 pref,r2,r_bohr,r_ang,a_ang,x,ovlp,rcut_ewald,area,zmin,zmax,zval,Lz,al1,al2,alen
logical clamped(natm)

ierr=0
qarr=0D0
chieq=0D0
pref=0.5D0*lam_eqeq*k_eqeq
atmqmin=-14D0
atmqmax=14D0

do i=1,natm
    atmchi(i)=chiparm(eleidx(i))
    atmJ(i)=Jparm(eleidx(i))
end do

if (ifpbc_in==0) then
    if (natm==1) then
        qarr(1)=chgnet
        chieq=atmchi(1)+atmJ(1)*qarr(1)
        return
    end if

    allocate(Jmat(natm,natm))
    Jmat=0D0
    do i=1,natm
        Jmat(i,i)=atmJ(i)
    end do

    noverlap=0
    !$OMP parallel do shared(Jmat,xyz_bohr,atmJ,natm,b2a_val,pref) &
    !$OMP private(i,j,r2,r_bohr,r_ang,a_ang,x,ovlp) reduction(+:noverlap) schedule(dynamic) num_threads(nthr)
    do i=1,natm-1
        do j=i+1,natm
            r2=(xyz_bohr(1,i)-xyz_bohr(1,j))**2+(xyz_bohr(2,i)-xyz_bohr(2,j))**2+&
               (xyz_bohr(3,i)-xyz_bohr(3,j))**2
            if (r2<1D-12) then
                noverlap=noverlap+1
                cycle
            end if
            r_bohr=sqrt(r2)
            r_ang=r_bohr*b2a_val
            a_ang=sqrt(atmJ(i)*atmJ(j))/k_eqeq
            x=a_ang*r_ang
            if (x<25D0) then
                ovlp=-((x-1D0)**2/r_ang)*exp(-x*x)
            else
                ovlp=0D0
            end if
            Jmat(i,j)=pref*(1D0/r_ang+ovlp)
            Jmat(j,i)=Jmat(i,j)
        end do
    end do
    !$OMP end parallel do
    if (noverlap>0) then
        deallocate(Jmat)
        ierr=2
        return
    end if
else
    allocate(J_LR(natm,natm),Jmat(natm,natm))
    J_LR=0D0
    Jmat=0D0
    cellv_eff=0D0
    Hinv=0D0
    hperp=1D0
    u1=0D0

    if (ifpbc_in==3) then
        cellv_eff=cellv
        z_axis=0D0
        call build_qeq_ewald3d(natm,xyz_bohr,cellv_eff,.false.,z_axis,nthr,J_LR,rcut_ewald,Hinv,hperp,ierr)
    else if (ifpbc_in==2) then
        a1=cellv(:,1)
        a2=cellv(:,2)
        c12(1)=a1(2)*a2(3)-a1(3)*a2(2)
        c12(2)=a1(3)*a2(1)-a1(1)*a2(3)
        c12(3)=a1(1)*a2(2)-a1(2)*a2(1)
        area=sqrt(sum(c12**2))
        if (area<1D-8) then
            deallocate(J_LR,Jmat)
            ierr=5
            return
        end if
        z_axis=c12/area
        zmin=dot_product(xyz_bohr(:,1),z_axis)
        zmax=zmin
        do i=2,natm
            zval=dot_product(xyz_bohr(:,i),z_axis)
            if (zval<zmin) zmin=zval
            if (zval>zmax) zmax=zval
        end do
        al1=sqrt(sum(a1**2))
        al2=sqrt(sum(a2**2))
        Lz=max(3D0*(zmax-zmin)+40D0,3D0*max(al1,al2))
        cellv_eff(:,1)=a1
        cellv_eff(:,2)=a2
        cellv_eff(:,3)=Lz*z_axis
        call build_qeq_ewald3d(natm,xyz_bohr,cellv_eff,.true.,z_axis,nthr,J_LR,rcut_ewald,Hinv,hperp,ierr)
    else if (ifpbc_in==1) then
        cellv_eff(:,1)=cellv(:,1)
        alen=sqrt(sum(cellv(:,1)**2))
        if (alen<1D-6) then
            deallocate(J_LR,Jmat)
            ierr=5
            return
        end if
        hperp(1)=alen
        u1=cellv(:,1)/alen
        call build_qeq_pbc1d(natm,xyz_bohr,cellv(:,1),nthr,J_LR,ierr)
    else
        deallocate(J_LR,Jmat)
        ierr=5
        return
    end if

    if (ierr/=0) then
        deallocate(J_LR,Jmat)
        return
    end if

    if (ifpbc_in>=2) then
        allocate(sfrac(3,natm))
        do i=1,natm
            sfrac(:,i)=matmul(Hinv,xyz_bohr(:,i))
        end do
    end if

    !$OMP parallel do shared(Jmat,J_LR,cellv_eff,hperp,sfrac,xyz_bohr,u1,atmJ,natm,&
    !$OMP ifpbc_in,b2a_val,pref) private(i,j,a_ang,d0,ds,rij,ovlp) schedule(dynamic) num_threads(nthr)
    do i=1,natm
        do j=i,natm
            a_ang=sqrt(atmJ(i)*atmJ(j))/k_eqeq
            if (i==j) then
                d0=0D0
                ovlp=eqeq_pbc_ovlp(ifpbc_in,cellv_eff(:,1),cellv_eff(:,2),cellv_eff(:,3),&
                hperp,d0,.true.,a_ang,b2a_val)
                Jmat(i,i)=atmJ(i)+pref*(J_LR(i,i)/b2a_val+ovlp)
            else
                if (ifpbc_in>=2) then
                    ds=sfrac(:,j)-sfrac(:,i)
                    ds(1)=ds(1)-dble(nint(ds(1)))
                    ds(2)=ds(2)-dble(nint(ds(2)))
                    if (ifpbc_in==3) ds(3)=ds(3)-dble(nint(ds(3)))
                    d0=ds(1)*cellv_eff(:,1)+ds(2)*cellv_eff(:,2)+ds(3)*cellv_eff(:,3)
                else
                    rij=xyz_bohr(:,j)-xyz_bohr(:,i)
                    d0=rij-dble(nint(dot_product(rij,u1)/hperp(1)))*cellv_eff(:,1)
                end if
                ovlp=eqeq_pbc_ovlp(ifpbc_in,cellv_eff(:,1),cellv_eff(:,2),cellv_eff(:,3),&
                hperp,d0,.false.,a_ang,b2a_val)
                Jmat(i,j)=pref*(J_LR(i,j)/b2a_val+ovlp)
                Jmat(j,i)=Jmat(i,j)
            end if
        end do
    end do
    !$OMP end parallel do
end if

call solve_QEq_system(natm,Jmat,atmchi,atmqmin,atmqmax,chgnet,0,qarr,chieq,clamped,nclamped,isolerr)
if (isolerr/=0) ierr=3
if (allocated(J_LR)) deallocate(J_LR)
if (allocated(sfrac)) deallocate(sfrac)
deallocate(Jmat)
end subroutine


!!---- Periodic short-range Gaussian overlap correction sum' E_0ij(R) (in Angstrom^-1) for EQEq
real*8 function eqeq_pbc_ovlp(ifpbc_in,a1,a2,a3,hperp,d0_bohr,same_atom,a_ang,b2a_val)
implicit none
integer,intent(in) :: ifpbc_in
real*8,intent(in) :: a1(3),a2(3),a3(3),hperp(3),d0_bohr(3),a_ang,b2a_val
logical,intent(in) :: same_atom

real*8 rcut_bohr,rcut2,dv(3),r2,r_ang,x,val
integer m1,m2,m3,n1,n2,n3

rcut_bohr=7D0/(a_ang*b2a_val)
rcut2=rcut_bohr*rcut_bohr
m1=ceiling(rcut_bohr/hperp(1)+0.5D0)
if (ifpbc_in>=2) then
    m2=ceiling(rcut_bohr/hperp(2)+0.5D0)
else
    m2=0
end if
if (ifpbc_in==3) then
    m3=ceiling(rcut_bohr/hperp(3)+0.5D0)
else
    m3=0
end if

val=0D0
do n1=-m1,m1
    do n2=-m2,m2
        do n3=-m3,m3
            if (same_atom.and.n1==0.and.n2==0.and.n3==0) cycle
            dv=d0_bohr+dble(n1)*a1+dble(n2)*a2+dble(n3)*a3
            r2=sum(dv**2)
            if (r2<=rcut2.and.r2>1D-12) then
                r_ang=sqrt(r2)*b2a_val
                x=a_ang*r_ang
                val=val-((x-1D0)**2/r_ang)*exp(-x*x)
            end if
        end do
    end do
end do
eqeq_pbc_ovlp=val
end function


!!---- Build 3D Ewald bare 1/R Coulomb matrix J_LR (in Hartree) for arbitrary triclinic cell
!! Optionally applies Yeh-Berkowitz 2D dipole slab correction along z_axis when do_2d_dip is .true.
subroutine build_qeq_ewald3d(natm,xyz_bohr,cellv,do_2d_dip,z_axis,nthr,J_LR,rcut_out,Hinv,hperp,ierr)
implicit none
integer,intent(in) :: natm,nthr
real*8,intent(in) :: xyz_bohr(3,natm),cellv(3,3),z_axis(3)
logical,intent(in) :: do_2d_dip
real*8,intent(out) :: J_LR(natm,natm),rcut_out,Hinv(3,3),hperp(3)
integer,intent(out) :: ierr

real*8,parameter :: pi=3.14159265358979323846D0
real*8,parameter :: twopi=6.28318530717958647692D0
real*8,parameter :: ewald_p=5.5D0
real*8 a1(3),a2(3),a3(3),c23(3),c31(3),c12(3),b1(3),b2(3),b3(3)
real*8 dv(3),d0(3),ds(3),kv(3),s(3,natm),zvals(natm)
real*8 detH,vol,eta,rcut,rcut2,rcutL,rcutL2,kcut,kcut2
real*8 bg,jreal_self,self_const,r2,r,val,k2,sum_wk,kr,sw,recip,zmean,fac2d
integer nr1,nr2,nr3,nk1,nk2,nk3,n1,n2,n3,m1,m2,m3,nL,iL,iL0,nk,ik,i,j,noverlap
real*8,allocatable :: Lvec(:,:),klist(:,:),wk(:),ck(:,:),sk(:,:)

ierr=0
J_LR=0D0
Hinv=0D0
hperp=0D0
rcut_out=0D0

a1=cellv(:,1)
a2=cellv(:,2)
a3=cellv(:,3)
c23(1)=a2(2)*a3(3)-a2(3)*a3(2)
c23(2)=a2(3)*a3(1)-a2(1)*a3(3)
c23(3)=a2(1)*a3(2)-a2(2)*a3(1)
c31(1)=a3(2)*a1(3)-a3(3)*a1(2)
c31(2)=a3(3)*a1(1)-a3(1)*a1(3)
c31(3)=a3(1)*a1(2)-a3(2)*a1(1)
c12(1)=a1(2)*a2(3)-a1(3)*a2(2)
c12(2)=a1(3)*a2(1)-a1(1)*a2(3)
c12(3)=a1(1)*a2(2)-a1(2)*a2(1)

detH=dot_product(a1,c23)
vol=abs(detH)
if (vol<1D-8) then
    ierr=5
    return
end if

b1=(twopi/detH)*c23
b2=(twopi/detH)*c31
b3=(twopi/detH)*c12
Hinv(1,:)=b1/twopi
Hinv(2,:)=b2/twopi
Hinv(3,:)=b3/twopi
hperp(1)=twopi/sqrt(sum(b1**2))
hperp(2)=twopi/sqrt(sum(b2**2))
hperp(3)=twopi/sqrt(sum(b3**2))

eta=2D0/(vol**(1D0/3D0))
rcut=ewald_p/eta
rcut2=rcut*rcut
rcut_out=rcut
kcut=2D0*ewald_p*eta
kcut2=kcut*kcut

do i=1,natm
    s(:,i)=matmul(Hinv,xyz_bohr(:,i))
end do

nr1=ceiling(rcut/hperp(1)+0.5D0)
nr2=ceiling(rcut/hperp(2)+0.5D0)
nr3=ceiling(rcut/hperp(3)+0.5D0)
rcutL=rcut+0.5D0*(sqrt(sum(a1**2))+sqrt(sum(a2**2))+sqrt(sum(a3**2)))
rcutL2=rcutL*rcutL

nL=0
do n1=-nr1,nr1
    do n2=-nr2,nr2
        do n3=-nr3,nr3
            dv=dble(n1)*a1+dble(n2)*a2+dble(n3)*a3
            if (sum(dv**2)<=rcutL2) nL=nL+1
        end do
    end do
end do
allocate(Lvec(3,nL))
iL=0
iL0=0
do n1=-nr1,nr1
    do n2=-nr2,nr2
        do n3=-nr3,nr3
            dv=dble(n1)*a1+dble(n2)*a2+dble(n3)*a3
            if (sum(dv**2)<=rcutL2) then
                iL=iL+1
                Lvec(:,iL)=dv
                if (n1==0.and.n2==0.and.n3==0) iL0=iL
            end if
        end do
    end do
end do

jreal_self=0D0
do iL=1,nL
    if (iL==iL0) cycle
    r2=sum(Lvec(:,iL)**2)
    if (r2<=rcut2.and.r2>1D-12) then
        r=sqrt(r2)
        jreal_self=jreal_self+erfc(eta*r)/r
    end if
end do

bg=-pi/(eta*eta*vol)
self_const=jreal_self-2D0*eta/sqrt(pi)+bg
do i=1,natm
    J_LR(i,i)=self_const
end do

noverlap=0
!$OMP parallel do shared(J_LR,s,a1,a2,a3,Lvec,nL,natm,rcut2,eta,bg) &
!$OMP private(i,j,iL,ds,d0,dv,r2,r,val) reduction(+:noverlap) schedule(dynamic) num_threads(nthr)
do i=1,natm-1
    do j=i+1,natm
        ds=s(:,j)-s(:,i)
        ds=ds-dble(nint(ds))
        d0=ds(1)*a1+ds(2)*a2+ds(3)*a3
        val=bg
        do iL=1,nL
            dv=d0+Lvec(:,iL)
            r2=sum(dv**2)
            if (r2<1D-12) then
                noverlap=noverlap+1
                cycle
            end if
            if (r2<=rcut2) then
                r=sqrt(r2)
                val=val+erfc(eta*r)/r
            end if
        end do
        J_LR(i,j)=val
        J_LR(j,i)=val
    end do
end do
!$OMP end parallel do
deallocate(Lvec)
if (noverlap>0) then
    ierr=2
    return
end if

!Reciprocal-space sum using half-space k vectors
nk1=ceiling(sqrt(sum(a1**2))*kcut/twopi)
nk2=ceiling(sqrt(sum(a2**2))*kcut/twopi)
nk3=ceiling(sqrt(sum(a3**2))*kcut/twopi)

nk=0
do m1=-nk1,nk1
    do m2=-nk2,nk2
        do m3=-nk3,nk3
            if (.not.(m1>0.or.(m1==0.and.m2>0).or.(m1==0.and.m2==0.and.m3>0))) cycle
            kv=dble(m1)*b1+dble(m2)*b2+dble(m3)*b3
            k2=sum(kv**2)
            if (k2>0D0.and.k2<=kcut2) nk=nk+1
        end do
    end do
end do

if (nk>0) then
    allocate(klist(3,nk),wk(nk),ck(nk,natm),sk(nk,natm))
    ik=0
    do m1=-nk1,nk1
        do m2=-nk2,nk2
            do m3=-nk3,nk3
                if (.not.(m1>0.or.(m1==0.and.m2>0).or.(m1==0.and.m2==0.and.m3>0))) cycle
                kv=dble(m1)*b1+dble(m2)*b2+dble(m3)*b3
                k2=sum(kv**2)
                if (k2>0D0.and.k2<=kcut2) then
                    ik=ik+1
                    klist(:,ik)=kv
                    wk(ik)=(8D0*pi/vol)*exp(-k2/(4D0*eta*eta))/k2
                end if
            end do
        end do
    end do
    sum_wk=sum(wk)
    do i=1,natm
        J_LR(i,i)=J_LR(i,i)+sum_wk
    end do

    !$OMP parallel do shared(ck,sk,klist,wk,xyz_bohr,nk,natm) private(i,ik,kr,sw) num_threads(nthr)
    do i=1,natm
        do ik=1,nk
            kr=dot_product(klist(:,ik),xyz_bohr(:,i))
            sw=sqrt(wk(ik))
            ck(ik,i)=sw*cos(kr)
            sk(ik,i)=sw*sin(kr)
        end do
    end do
    !$OMP end parallel do

    !$OMP parallel do shared(J_LR,ck,sk,natm) private(i,j,recip) schedule(dynamic) num_threads(nthr)
    do i=1,natm-1
        do j=i+1,natm
            recip=dot_product(ck(:,i),ck(:,j))+dot_product(sk(:,i),sk(:,j))
            J_LR(i,j)=J_LR(i,j)+recip
            J_LR(j,i)=J_LR(i,j)
        end do
    end do
    !$OMP end parallel do
    deallocate(klist,wk,ck,sk)
end if

!Yeh-Berkowitz 2D dipole correction (+4*pi/vol * z_i * z_j) removes inter-slab dipole coupling
if (do_2d_dip) then
    do i=1,natm
        zvals(i)=dot_product(xyz_bohr(:,i),z_axis)
    end do
    zmean=sum(zvals)/dble(natm)
    zvals=zvals-zmean
    fac2d=4D0*pi/vol
    do i=1,natm
        do j=1,natm
            J_LR(i,j)=J_LR(i,j)+fac2d*zvals(i)*zvals(j)
        end do
    end do
end if
end subroutine


!!---- Build 1D periodic bare 1/R Coulomb matrix J_LR (in Hartree) along a1
subroutine build_qeq_pbc1d(natm,xyz_bohr,a1,nthr,J_LR,ierr)
implicit none
integer,intent(in) :: natm,nthr
real*8,intent(in) :: xyz_bohr(3,natm),a1(3)
real*8,intent(out) :: J_LR(natm,natm)
integer,intent(out) :: ierr

real*8 u1(3),rij(3),alen,zraw,dperp2,z,r02,val,na,c3,c5,m2
integer i,j,n,nmax,noverlap

ierr=0
J_LR=0D0
alen=sqrt(sum(a1**2))
if (alen<1D-6) then
    ierr=5
    return
end if
u1=a1/alen

noverlap=0
!$OMP parallel do shared(J_LR,xyz_bohr,u1,alen,natm) &
!$OMP private(i,j,rij,zraw,dperp2,z,r02,val,nmax,n,na,c3,c5,m2) reduction(+:noverlap) schedule(dynamic) num_threads(nthr)
do i=1,natm-1
    do j=i+1,natm
        rij=xyz_bohr(:,j)-xyz_bohr(:,i)
        zraw=dot_product(rij,u1)
        dperp2=max(0D0,dot_product(rij,rij)-zraw*zraw)
        z=zraw-alen*dble(nint(zraw/alen))
        r02=dperp2+z*z
        if (r02<1D-12) then
            noverlap=noverlap+1
            cycle
        end if
        val=1D0/sqrt(r02)
        nmax=max(100,int(10D0*sqrt(r02)/alen)+10)
        do n=1,nmax
            na=dble(n)*alen
            val=val+1D0/sqrt(dperp2+(na+z)**2)+1D0/sqrt(dperp2+(na-z)**2)-2D0/na
        end do
        !Midpoint Euler-Maclaurin asymptotic tail for sum_{n>nmax} (c3/n^3 + c5/n^5)
        c3=(2D0*z*z-dperp2)/(alen**3)
        c5=(3D0*dperp2*dperp2-24D0*dperp2*z*z+8D0*z**4)/(4D0*alen**5)
        m2=(dble(nmax)+0.5D0)**2
        val=val+c3*(0.5D0/m2-1D0/(8D0*m2*m2))+c5*(0.25D0/(m2*m2))
        J_LR(i,j)=val
        J_LR(j,i)=val
    end do
end do
!$OMP end parallel do
if (noverlap>0) ierr=2
end subroutine


!!---- Periodic short-range Slater shielding correction sum' [J_AB^STO(r) - 1/r] (in Hartree)
real*8 function qeq_pbc_dJ_sto(ifpbc_in,a1,a2,a3,hperp,d0,same_atom,nA,zA,nB,zB,rcut_cap)
implicit none
integer,intent(in) :: ifpbc_in,nA,nB
real*8,intent(in) :: a1(3),a2(3),a3(3),hperp(3),d0(3),zA,zB,rcut_cap
logical,intent(in) :: same_atom

real*8,external :: J_slater_ns
real*8 aR_cut,rshld,rshld2,dv(3),r2,r,val
integer m1,m2,m3,n1,n2,n3

aR_cut=28D0+4D0*dble(max(nA,nB))
rshld=min(aR_cut/(2D0*min(zA,zB)),rcut_cap)
rshld2=rshld*rshld

m1=ceiling(rshld/hperp(1)+0.5D0)
if (ifpbc_in>=2) then
    m2=ceiling(rshld/hperp(2)+0.5D0)
else
    m2=0
end if
if (ifpbc_in==3) then
    m3=ceiling(rshld/hperp(3)+0.5D0)
else
    m3=0
end if

val=0D0
do n1=-m1,m1
    do n2=-m2,m2
        do n3=-m3,m3
            if (same_atom.and.n1==0.and.n2==0.and.n3==0) cycle
            dv=d0+dble(n1)*a1+dble(n2)*a2+dble(n3)*a3
            r2=sum(dv**2)
            if (r2<=rshld2.and.r2>1D-12) then
                r=sqrt(r2)
                val=val+(J_slater_ns(nA,zA,nB,zB,r)-1D0/r)
            end if
        end do
    end do
end do
qeq_pbc_dJ_sto=val
end function


!!---- Exact 3D Fourier form factor of a normalized ns Slater-type orbital
real*8 function qeq_sto_form_factor(n,z,k)
implicit none
integer,intent(in) :: n
real*8,intent(in) :: z,k
real*8 u

u=k/(2D0*z)
if (u<1D-5) then
    qeq_sto_form_factor=1D0-dble((2*n+1)*(2*n+2))*u*u/6D0
else if (n==1) then
    qeq_sto_form_factor=1D0/((1D0+u*u)**2)
else
    qeq_sto_form_factor=sin(dble(2*n)*atan(u))/(dble(2*n)*u*((1D0+u*u)**n))
end if
end function


!!---- Exact 3D periodic STO Coulomb integral in reciprocal space (zero k=0 convention, in Hartree)
real*8 function qeq_pbc3d_sto_recip(a1,a2,a3,b1,b2,b3,vol,d0,same_atom,nA,zA,nB,zB,kcut)
implicit none
real*8,intent(in) :: a1(3),a2(3),a3(3),b1(3),b2(3),b3(3),vol,d0(3),zA,zB,kcut
integer,intent(in) :: nA,nB
logical,intent(in) :: same_atom

real*8,external :: J_slater_ns,qeq_sto_form_factor
real*8,parameter :: pi=3.14159265358979323846D0,twopi=6.28318530717958647692D0
real*8 kcut2,kv(3),k2,kn,fA,fB,val
integer nk1,nk2,nk3,m1,m2,m3

kcut2=kcut*kcut
nk1=ceiling(sqrt(sum(a1**2))*kcut/twopi)
nk2=ceiling(sqrt(sum(a2**2))*kcut/twopi)
nk3=ceiling(sqrt(sum(a3**2))*kcut/twopi)
val=0D0
do m1=-nk1,nk1
    do m2=-nk2,nk2
        do m3=-nk3,nk3
            if (.not.(m1>0.or.(m1==0.and.m2>0).or.(m1==0.and.m2==0.and.m3>0))) cycle
            kv=dble(m1)*b1+dble(m2)*b2+dble(m3)*b3
            k2=sum(kv**2)
            if (k2>0D0.and.k2<=kcut2) then
                kn=sqrt(k2)
                fA=qeq_sto_form_factor(nA,zA,kn)
                if (same_atom) then
                    val=val+(fA*fA)/k2
                else
                    fB=qeq_sto_form_factor(nB,zB,kn)
                    val=val+(fA*fB*cos(dot_product(kv,d0)))/k2
                end if
            end if
        end do
    end do
end do
val=(8D0*pi/vol)*val
if (same_atom) val=val-J_slater_ns(nA,zA,nA,zA,0D0)
qeq_pbc3d_sto_recip=val
end function


!!---- Exact 3D periodic STO pair integral (minus J_self on diagonal, zero k=0 convention, in eV)
!! Chooses between real-space Ewald + quadrupole-corrected STO shielding and reciprocal-space STO form factors
real*8 function qeq_pbc3d_Jpair(a1,a2,a3,b1,b2,b3,hperp,vol,d0,same_atom,nA,zA,r2A,nB,zB,r2B,J_LR_eV,au2eV_val)
implicit none
real*8,intent(in) :: a1(3),a2(3),a3(3),b1(3),b2(3),b3(3),hperp(3),vol,d0(3)
real*8,intent(in) :: zA,r2A,zB,r2B,J_LR_eV,au2eV_val
integer,intent(in) :: nA,nB
logical,intent(in) :: same_atom

real*8,external :: qeq_pbc_dJ_sto,qeq_pbc3d_sto_recip
real*8,parameter :: pi=3.14159265358979323846D0
real*8 aR_cut,rshld,est_nL,a1s,a2s,log_kcut,kcut,est_nk,val_au
integer ppow

aR_cut=28D0+4D0*dble(max(nA,nB))
rshld=aR_cut/(2D0*min(zA,zB))
est_nL=(4D0*pi/3D0)*(rshld**3)/vol
if (est_nL>4000D0) then
    a1s=2D0*zA
    a2s=2D0*zB
    ppow=2*nA+2*nB+3
    log_kcut=(log(2D11/(pi*dble(ppow)))+dble(2*nA+2)*log(a1s)+dble(2*nB+2)*log(a2s))/dble(ppow)
    kcut=max(2.5D0*max(a1s,a2s),exp(log_kcut))
    est_nk=(kcut**3*vol)/(12D0*pi*pi)
    if (est_nk<est_nL) then
        val_au=qeq_pbc3d_sto_recip(a1,a2,a3,b1,b2,b3,vol,d0,same_atom,nA,zA,nB,zB,kcut)
        qeq_pbc3d_Jpair=val_au*au2eV_val
        return
    end if
end if

val_au=qeq_pbc_dJ_sto(3,a1,a2,a3,hperp,d0,same_atom,nA,zA,nB,zB,rshld+1D0)+&
       (2D0*pi/(3D0*vol))*(r2A+r2B)
qeq_pbc3d_Jpair=J_LR_eV+val_au*au2eV_val
end function


!!---- Solve QEq linear system with optional active-set valence-shell bounds (eqs. 5, 13)
!! Solves: sum_j J_ij Q_j - chi_eq = -chi_i^0,  sum_j Q_j = Q_tot
!! subject to qmin_i <= Q_i <= qmax_i when ichgbound == 1.
subroutine solve_QEq_system(natm,Jmat,atmchi,atmqmin,atmqmax,chgnet,ichgbound,&
qarr,chieq,clamped,nclamped,ierr)
implicit none
integer,intent(in) :: natm,ichgbound
real*8,intent(in) :: Jmat(natm,natm),atmchi(natm),atmqmin(natm),atmqmax(natm),chgnet
real*8,intent(out) :: qarr(natm),chieq
logical,intent(out) :: clamped(natm)
integer,intent(out) :: nclamped,ierr

integer i,j,u,v,nfree,ndim,info,ias,maxas,iworst,irel,nlo,nhi
integer freeidx(natm),btype(natm)
integer,allocatable :: ipiv(:)
real*8,allocatable :: Amat(:,:),rhs(:)
real*8 qfixedsum,viol,maxviol,chii,kktviol,maxkkt,chi_lo,chi_hi
logical is_pd
real*8,parameter :: btol=1D-9

ierr=0
clamped=.false.
btype=0 !0: free; -1: clamped at qmin; +1: clamped at qmax
qarr=0D0
chieq=0D0

if (natm==1) then
    qarr(1)=chgnet
    chieq=atmchi(1)+Jmat(1,1)*qarr(1)
    if (ichgbound==1.and.atmqmax(1)-atmqmin(1)>btol) then
        if (qarr(1)<=atmqmin(1)+btol.or.qarr(1)>=atmqmax(1)-btol) clamped(1)=.true.
    end if
    nclamped=count(clamped)
    return
end if

if (ichgbound==1) then
    call qeq_solve_reduced_pd(natm,Jmat,atmchi,chgnet,is_pd,qarr)
    if (.not.is_pd) then
        call qeq_solve_indef_qp(natm,Jmat,atmchi,atmqmin,atmqmax,chgnet,qarr,chieq,clamped,nclamped)
        return
    end if
    if (all(qarr>=atmqmin-btol.and.qarr<=atmqmax+btol)) then
        chieq=sum(atmchi+matmul(Jmat,qarr))/dble(natm)
        clamped=.false.
        nclamped=0
        return
    end if
    qarr=0D0
end if

maxas=max(20,4*natm)

do ias=1,maxas
    nfree=0
    qfixedsum=0D0
    do i=1,natm
        if (.not.clamped(i)) then
            nfree=nfree+1
            freeidx(nfree)=i
        else
            qfixedsum=qfixedsum+qarr(i)
        end if
    end do

    if (nfree==0) then
        !All atoms clamped at boundaries; use KKT midpoint chemical potential before release check
        chi_lo=-1D99
        chi_hi=1D99
        nlo=0
        nhi=0
        do i=1,natm
            chii=atmchi(i)+dot_product(Jmat(i,:),qarr(:))
            if (btype(i)==-1) then
                nlo=nlo+1
                if (chii<chi_hi) chi_hi=chii
            else if (btype(i)==1) then
                nhi=nhi+1
                if (chii>chi_lo) chi_lo=chii
            end if
        end do
        if (nlo>0.and.nhi>0) then
            chieq=0.5D0*(chi_lo+chi_hi)
        else
            chieq=0D0
            do i=1,natm
                chieq=chieq+atmchi(i)+dot_product(Jmat(i,:),qarr(:))
            end do
            chieq=chieq/dble(natm)
        end if
    else
        ndim=nfree+1
        allocate(Amat(ndim,ndim),rhs(ndim),ipiv(ndim))
        Amat=0D0
        rhs=0D0

        do u=1,nfree
            i=freeidx(u)
            do v=1,nfree
                Amat(u,v)=Jmat(i,freeidx(v))
            end do
            Amat(u,ndim)=-1D0
            Amat(ndim,u)=1D0
            rhs(u)=-atmchi(i)
            do j=1,natm
                if (clamped(j)) rhs(u)=rhs(u)-Jmat(i,j)*qarr(j)
            end do
        end do
        rhs(ndim)=chgnet-qfixedsum

        call dgesv(ndim,1,Amat,ndim,ipiv,rhs,ndim,info)
        if (info/=0) then
            deallocate(Amat,rhs,ipiv)
            ierr=info
            return
        end if

        do u=1,nfree
            qarr(freeidx(u))=rhs(u)
        end do
        chieq=rhs(ndim)
        deallocate(Amat,rhs,ipiv)

        if (ichgbound==0) exit

        !Check if any free atom violates valence-shell charge bounds
        iworst=0
        maxviol=btol
        do u=1,nfree
            i=freeidx(u)
            if (qarr(i)<atmqmin(i)-maxviol) then
                maxviol=atmqmin(i)-qarr(i)
                iworst=i
            else if (qarr(i)>atmqmax(i)+maxviol) then
                maxviol=qarr(i)-atmqmax(i)
                iworst=i
            end if
        end do

        if (iworst>0) then
            clamped(iworst)=.true.
            if (qarr(iworst)<atmqmin(iworst)) then
                qarr(iworst)=atmqmin(iworst)
                btype(iworst)=-1
            else
                qarr(iworst)=atmqmax(iworst)
                btype(iworst)=1
            end if
            cycle
        end if
    end if

    !All free atoms satisfy bounds; verify KKT optimality for clamped atoms
    irel=0
    maxkkt=1D-7
    do i=1,natm
        if (.not.clamped(i)) cycle
        chii=atmchi(i)+dot_product(Jmat(i,:),qarr(:))
        if (btype(i)==-1) then
            !Optimal at lower bound iff chii >= chieq
            kktviol=chieq-chii
            if (kktviol>maxkkt) then
                maxkkt=kktviol
                irel=i
            end if
        else if (btype(i)==1) then
            !Optimal at upper bound iff chii <= chieq
            kktviol=chii-chieq
            if (kktviol>maxkkt) then
                maxkkt=kktviol
                irel=i
            end if
        end if
    end do

    if (irel>0.and.ias<maxas-2) then
        clamped(irel)=.false.
        btype(irel)=0
        cycle
    end if

    exit
end do

nclamped=count(clamped)
end subroutine


!!---- Test strict positive-definiteness of charge-conserving reduced QEq Hessian and solve if PD
subroutine qeq_solve_reduced_pd(nf,Jsub,gsub,qtot_sub,is_pd,qsub)
implicit none
integer,intent(in) :: nf
real*8,intent(in) :: Jsub(nf,nf),gsub(nf),qtot_sub
logical,intent(out) :: is_pd
real*8,intent(out) :: qsub(nf)

real*8,allocatable :: Hred(:,:),u(:),p(:),w(:),g0(:),y(:)
real*8 beta,alpha,s,qmean,mindiag
integer i,j,m,info

is_pd=.false.
qsub=0D0
if (nf==1) then
    is_pd=.true.
    qsub(1)=qtot_sub
    return
end if

m=nf-1
allocate(Hred(m,m),u(nf),p(nf),w(nf),g0(nf),y(m))
u=1D0
u(1)=1D0+sqrt(dble(nf))
beta=1D0/(dble(nf)+sqrt(dble(nf)))
p=beta*matmul(Jsub,u)
alpha=0.5D0*beta*dot_product(u,p)
w=p-alpha*u
do j=1,m
    do i=1,j
        Hred(i,j)=Jsub(i+1,j+1)-w(i+1)-w(j+1)
    end do
end do

call dpotrf('U',m,Hred,m,info)
if (info/=0) then
    deallocate(Hred,u,p,w,g0,y)
    return
end if
mindiag=Hred(1,1)
do i=2,m
    if (Hred(i,i)<mindiag) mindiag=Hred(i,i)
end do
if (mindiag<1D-6) then
    deallocate(Hred,u,p,w,g0,y)
    return
end if

qmean=qtot_sub/dble(nf)
g0=gsub+qmean*sum(Jsub,dim=2)
s=beta*dot_product(u,g0)
do i=1,m
    y(i)=-(g0(i+1)-s)
end do
call dpotrs('U',m,1,Hred,m,y,m,info)
if (info/=0) then
    deallocate(Hred,u,p,w,g0,y)
    return
end if

is_pd=.true.
s=beta*sum(y)
qsub(1)=qmean-s*u(1)
do i=1,m
    qsub(i+1)=qmean+y(i)-s
end do
deallocate(Hred,u,p,w,g0,y)
end subroutine


!!---- Exact Euclidean projection onto {q : sum(q) = qtot, l <= q <= u}
!! Note: zin and qout must NOT alias the same actual array
subroutine qeq_project_box_simplex(natm,zin,l,u,qtot,qout,mu)
implicit none
integer,intent(in) :: natm
real*8,intent(in) :: zin(natm),l(natm),u(natm),qtot
real*8,intent(out) :: qout(natm),mu

real*8 mulo,muhi,s,munew,qi
integer i,it,nact

mulo=minval(zin-u)-1D0
muhi=maxval(zin-l)+1D0
mu=0.5D0*(mulo+muhi)
do it=1,100
    s=0D0
    nact=0
    do i=1,natm
        qi=zin(i)-mu
        if (qi<=l(i)) then
            qout(i)=l(i)
        else if (qi>=u(i)) then
            qout(i)=u(i)
        else
            qout(i)=qi
            nact=nact+1
        end if
        s=s+qout(i)
    end do
    if (abs(s-qtot)<=1D-14*max(1D0,abs(qtot))) exit
    if (s>qtot) then
        mulo=mu
    else
        muhi=mu
    end if
    if (muhi-mulo<=1D-14*max(1D0,abs(mu))) exit
    if (nact>0) then
        munew=mu+(s-qtot)/dble(nact)
        if (munew>mulo.and.munew<muhi) then
            mu=munew
        else
            mu=0.5D0*(mulo+muhi)
        end if
    else
        mu=0.5D0*(mulo+muhi)
    end if
end do
end subroutine


!!---- Bound- and neutrality-constrained QEq energy minimizer for indefinite or nearly singular Hessians
subroutine qeq_solve_indef_qp(natm,Jmat,atmchi,l,u,qtot,qarr,chieq,clamped,nclamped)
implicit none
integer,intent(in) :: natm
real*8,intent(in) :: Jmat(natm,natm),atmchi(natm),l(natm),u(natm),qtot
real*8,intent(out) :: qarr(natm),chieq
logical,intent(out) :: clamped(natm)
integer,intent(out) :: nclamped

real*8,parameter :: btol=1D-9
real*8 q(natm),qproj(natm),qnew(natm),qtmp(natm),g(natm),gnew(natm),d(natm),Jd(natm)
real*8 z0(natm),svec(natm),yvec(natm)
real*8 mu,alpha,L_est,gd,dJd,tmax,t,ss,sy,kkt_err,chi_lo,chi_hi,err_i,qfixedsum,tnew
integer i,j,it,maxit,nfree,nlo,nhi,same_act,freeidx(natm)
logical is_free(natm),prev_free(natm),sub_pd
real*8,allocatable :: Jsub(:,:),gsub(:),qsub(:),dq(:)

z0=0D0
call qeq_project_box_simplex(natm,z0,l,u,qtot,q,mu)
g=atmchi+matmul(Jmat,q)
L_est=max(maxval(abs(Jmat)),1D0)
alpha=1D0/L_est
prev_free=.false.
same_act=0
chieq=0D0
maxit=max(500,4*natm)

do it=1,maxit
    nfree=0
    nlo=0
    nhi=0
    chi_lo=-1D99
    chi_hi=1D99
    is_free=.false.
    do i=1,natm
        if (u(i)-l(i)<=btol) then
            !Fixed range variable
        else if (q(i)<=l(i)+btol) then
            nlo=nlo+1
            if (g(i)<chi_hi) chi_hi=g(i)
        else if (q(i)>=u(i)-btol) then
            nhi=nhi+1
            if (g(i)>chi_lo) chi_lo=g(i)
        else
            is_free(i)=.true.
            nfree=nfree+1
            freeidx(nfree)=i
        end if
    end do
    if (nfree>0) then
        chieq=0D0
        do i=1,nfree
            chieq=chieq+g(freeidx(i))
        end do
        chieq=chieq/dble(nfree)
    else if (nlo>0.and.nhi>0) then
        chieq=0.5D0*(chi_lo+chi_hi)
    else
        chieq=sum(g)/dble(natm)
    end if

    kkt_err=0D0
    do i=1,natm
        if (u(i)-l(i)<=btol) cycle
        if (is_free(i)) then
            err_i=abs(g(i)-chieq)
        else if (q(i)<=l(i)+btol) then
            err_i=max(0D0,chieq-g(i))
        else
            err_i=max(0D0,g(i)-chieq)
        end if
        if (err_i>kkt_err) kkt_err=err_i
    end do
    if (kkt_err<1D-10) exit

    if (all(is_free.eqv.prev_free)) then
        same_act=same_act+1
    else
        same_act=0
        prev_free=is_free
    end if

    if (same_act>=2.and.nfree>=2) then
        allocate(Jsub(nfree,nfree),gsub(nfree),qsub(nfree),dq(nfree))
        qfixedsum=0D0
        do i=1,natm
            if (.not.is_free(i)) qfixedsum=qfixedsum+q(i)
        end do
        do i=1,nfree
            gsub(i)=atmchi(freeidx(i))
            do j=1,natm
                if (.not.is_free(j)) gsub(i)=gsub(i)+Jmat(freeidx(i),j)*q(j)
            end do
            do j=1,nfree
                Jsub(i,j)=Jmat(freeidx(i),freeidx(j))
            end do
        end do
        call qeq_solve_reduced_pd(nfree,Jsub,gsub,qtot-qfixedsum,sub_pd,qsub)
        if (sub_pd) then
            do i=1,nfree
                dq(i)=qsub(i)-q(freeidx(i))
            end do
            tnew=1D0
            do i=1,nfree
                j=freeidx(i)
                if (dq(i)>1D-15) tnew=min(tnew,(u(j)-q(j))/dq(i))
                if (dq(i)<-1D-15) tnew=min(tnew,(l(j)-q(j))/dq(i))
            end do
            tnew=max(0D0,min(1D0,tnew))
            if (tnew>1D-12) then
                do i=1,nfree
                    j=freeidx(i)
                    q(j)=min(max(q(j)+tnew*dq(i),l(j)),u(j))
                end do
                qtmp=q
                call qeq_project_box_simplex(natm,qtmp,l,u,qtot,q,mu)
                g=atmchi+matmul(Jmat,q)
                same_act=0
                deallocate(Jsub,gsub,qsub,dq)
                cycle
            end if
        end if
        deallocate(Jsub,gsub,qsub,dq)
    end if

    qtmp=q-alpha*g
    call qeq_project_box_simplex(natm,qtmp,l,u,qtot,qproj,mu)
    d=qproj-q
    if (maxval(abs(d))<1D-14) then
        qtmp=q-g
        call qeq_project_box_simplex(natm,qtmp,l,u,qtot,qproj,mu)
        d=qproj-q
        if (maxval(abs(d))<1D-14) exit
    end if
    Jd=matmul(Jmat,d)
    gd=dot_product(g,d)
    dJd=dot_product(d,Jd)
    tmax=1D30
    do i=1,natm
        if (d(i)>1D-15) tmax=min(tmax,(u(i)-q(i))/d(i))
        if (d(i)<-1D-15) tmax=min(tmax,(l(i)-q(i))/d(i))
    end do
    tmax=max(1D0,tmax)
    if (dJd<=1D-14*dot_product(d,d)) then
        t=tmax
    else
        t=min(tmax,-gd/dJd)
    end if
    qnew=min(max(q+t*d,l),u)
    if (mod(it,20)==0.or.abs(t-tmax)<1D-12) then
        qtmp=qnew
        call qeq_project_box_simplex(natm,qtmp,l,u,qtot,qnew,mu)
        gnew=atmchi+matmul(Jmat,qnew)
    else
        gnew=g+t*Jd
    end if
    svec=qnew-q
    yvec=gnew-g
    ss=dot_product(svec,svec)
    sy=dot_product(svec,yvec)
    if (sy>1D-14*ss) then
        alpha=min(max(ss/sy,1D-6),1D4)
    else
        alpha=min(max(alpha*2D0,1D0/L_est),1D4)
    end if
    q=qnew
    g=gnew
end do

call qeq_project_box_simplex(natm,q,l,u,qtot,qarr,mu)
clamped=.false.
do i=1,natm
    if (u(i)-l(i)>btol) then
        if (qarr(i)<=l(i)+btol.or.qarr(i)>=u(i)-btol) clamped(i)=.true.
    end if
end do
nclamped=count(clamped)
end subroutine


!!---- Exact two-center Coulomb integral J_AB(R) between normalized ns Slater-type orbitals
!! Computes J_AB(R) = int int |phi_A(r1)|^2 * (1/|r1-r2|) * |phi_B(r2)|^2 dr1 dr2
!! where phi_A(r) = N_A * r^(nA-1) * exp(-zA * r) is a normalized valence ns STO.
!! Inputs: nA_in, nB_in (principal quantum numbers >= 1), zA_in, zB_in (Bohr^-1), R (Bohr).
!! Output: J_AB in Hartree (atomic units).
!! Uses analytical spherical convolution + peak-centered strictly-positive Kummer 1F1 series
!! for full 15-16 digit accuracy across all n=1..7, all R >= 0, and equal/unequal exponents.
real*8 function J_slater_ns(nA_in,zA_in,nB_in,zB_in,R)
implicit none
integer,intent(in) :: nA_in,nB_in
real*8,intent(in) :: zA_in,zB_in,R

real*8,external :: lnfact
integer nA,nB,p,q,k,j,m,l,l0
real*8 zA,zB,a,b,ab,aR,bR,t,loga,logb,logab,logR
real*8 val,s,log_term,sum_vb,term,VB,exp_maR,exp_mbR
real*8 I_plus,I_out,I_in,sj,log_c,log_pref,log_T0,base,s_rel,tr,wj
real*8 w(0:30)

!Order so that zA <= zB (hence a <= b and t = (b-a)*R >= 0)
if (zA_in<=zB_in) then
    nA=nA_in; zA=zA_in; nB=nB_in; zB=zB_in
else
    nA=nB_in; zA=zB_in; nB=nA_in; zB=zA_in
end if

p=2*nA
q=2*nB
a=2D0*zA
b=2D0*zB
ab=a+b
loga=log(a)
logb=log(b)
logab=log(ab)

!Short-distance limit R -> 0
if (R<1D-10) then
    val=b/dble(q)
    s=0D0
    do k=0,p-1
        log_term=lnfact(q+k-1)-lnfact(k)-lnfact(q)&
                 +dble(k)*loga+dble(q+1)*logb-dble(q+k)*logab
        s=s+(dble(p-k)/dble(p))*exp(log_term)
    end do
    J_slater_ns=val-s
    return
end if

aR=a*R
!Long-range asymptotic limit (both aR > 80 and bR >= aR > 80: overlap < 1e-19/R for n <= 7)
if (aR>80D0) then
    J_slater_ns=1D0/R
    return
end if

bR=b*R
logR=log(R)

!Electrostatic potential of orbital B at distance R: V_B(R)
if (bR>80D0) then
    VB=1D0/R
else
    sum_vb=0D0
    term=1D0
    do k=0,q-1
        sum_vb=sum_vb+(dble(q-k)/dble(q))*term
        term=term*bR/dble(k+1)
    end do
    VB=(1D0-exp(-bR)*sum_vb)/R
end if

do j=0,p-1
    w(j)=dble((p-j)*(p-j+1))/dble(2*p)
end do

!I_plus = int_0^inf (P_B(r)/r) * G_A(R+r) dr
exp_maR=exp(-aR)
I_plus=0D0
do j=0,p-1
    sj=0D0
    do m=0,j
        log_c=lnfact(q+m-1)-lnfact(q)-lnfact(m)-lnfact(j-m)&
              +dble(j)*loga+dble(q+1)*logb-dble(q+m)*logab+dble(j-m)*logR
        sj=sj+exp(log_c)
    end do
    I_plus=I_plus+w(j)*sj
end do
I_plus=I_plus*exp_maR/a

!I_out = int_R^inf (P_B(r)/r) * G_A(r-R) dr
I_out=0D0
if (bR<=80D0) then
    exp_mbR=exp(-bR)
    do j=0,p-1
        sj=0D0
        do m=0,q-1
            log_c=lnfact(q-1)-lnfact(m)-lnfact(q-1-m)&
                  +lnfact(m+j)-lnfact(q)-lnfact(j)&
                  +dble(j)*loga+dble(q+1)*logb-dble(m+j+1)*logab+dble(q-1-m)*logR
            sj=sj+exp(log_c)
        end do
        I_out=I_out+w(j)*sj
    end do
    I_out=I_out*exp_mbR/a
end if

!I_in = int_0^R (P_B(r)/r) * G_A(R-r) dr via peak-centered strictly-positive Kummer 1F1 series
t=(b-a)*R
I_in=0D0
do j=0,p-1
    wj=w(j)
    log_pref=log(wj)-log(a*dble(q))+dble(q+1)*logb+dble(j)*loga&
             +dble(q+j)*logR-lnfact(j)-aR
    if (t<1D-14) then
        I_in=I_in+exp(log_pref+lnfact(j)-lnfact(q+j))
    else
        l0=max(0,int(t))
        log_T0=-t+dble(l0)*log(t)+lnfact(j+l0)-lnfact(q+j+l0)-lnfact(l0)
        if (log_pref+log_T0>-700D0) then
            base=exp(log_pref+log_T0)
            s_rel=1D0
            !Sum upward from peak l0
            tr=1D0
            l=l0
            do while(.true.)
                l=l+1
                tr=tr*dble(j+l)*t/(dble(q+j+l)*dble(l))
                s_rel=s_rel+tr
                if (tr<=1D-16*s_rel) exit
            end do
            !Sum downward from peak l0
            tr=1D0
            l=l0
            do while(l>0)
                tr=tr*dble(q+j+l)*dble(l)/(dble(j+l)*t)
                s_rel=s_rel+tr
                l=l-1
                if (tr<=1D-16*s_rel) exit
            end do
            I_in=I_in+base*s_rel
        end if
    end if
end do

J_slater_ns=VB-(I_in+I_out-I_plus)/(2D0*R)
end function


!!--------- Calculate Bond Capacity Electronegativity Equilibration (EEQBC) atomic charges ---------
!!  J. Chem. Phys., 162, 214109 (2025)
!! Parameters and pairwise DFT-D3 vdW radii are taken from github.com/grimme-lab/multicharge
!!------------------------------------------------------------------------------------------------
subroutine EEQBC
use defvar
use util
implicit real*8 (a-h,o-z)
integer eleidx(ncenter),isel,iatm,iele,ifound,ierr
real*8 chiparm(nelesupp),etaparm(nelesupp),radparm(nelesupp)
real*8 kcnchiparm(nelesupp),kqchiparm(nelesupp),kqetaparm(nelesupp)
real*8 capparm(nelesupp),rcovparm(nelesupp),avgcnparm(nelesupp),enparm(nelesupp)
real*8 xyz_bohr(3,ncenter),qarr(ncenter),dipvec(3),cellv(3,3)
real*8 chgnet,rlambda,dipnorm,tmpchg

write(*,*)
write(*,"(a)") " Citation of EEQBC method: T. Froitzheim, M. Mueller, A. Hansen, S. Grimme, &
&J. Chem. Phys., 162, 214109 (2025)"

!Determine default net charge from loaded file information if available
if (loadcharge/=-99) then
    chgnet=dble(loadcharge)
else if (nelec>0D0) then
    tmpchg=sum(a(:)%charge)-nelec
    if (abs(tmpchg-nint(tmpchg))<1D-3) then
        chgnet=dble(nint(tmpchg))
    else
        chgnet=tmpchg
    end if
else
    chgnet=0D0
end if

call genEEQBCparm(chiparm,etaparm,radparm,kcnchiparm,kqchiparm,kqetaparm,&
capparm,rcovparm,avgcnparm,enparm)

do iatm=1,ncenter
    eleidx(iatm)=a(iatm)%index
    xyz_bohr(1,iatm)=a(iatm)%x
    xyz_bohr(2,iatm)=a(iatm)%y
    xyz_bohr(3,iatm)=a(iatm)%z
end do

EEQBCcyc: do while(.true.)
    write(*,*)
    call menutitle("Bond Capacity Electronegativity Equilibration (EEQBC)",10,1)
    write(*,*) "-1 Return"
    write(*,*) " 0 Start calculation"
    write(*,"(a,f8.3)") "  1 Set net charge of system, current:",chgnet
    read(*,*) isel

    if (isel==-1) then
        return
    else if (isel==1) then
        write(*,*) "Input net charge of the system, e.g. 0 or -1"
        read(*,*) chgnet
    else if (isel==0) then
        ifound=1
        do iatm=1,ncenter
            iele=eleidx(iatm)
            if (iele<1.or.iele>103) then
                write(*,"(' Error: Atom',i6,'(',a2,') is not supported by EEQBC (Z=1..103), index=',i4)") &
                iatm,a(iatm)%name,iele
                ifound=0
                exit
            end if
        end do
        if (ifound==0) cycle EEQBCcyc

        cellv(:,1)=cellv1(:)
        cellv(:,2)=cellv2(:)
        cellv(:,3)=cellv3(:)

        if (ifPBC==3) then
            write(*,"(/,a)") " 3D periodic boundary condition is enabled (real-space lattice summation)"
        else if (ifPBC==2) then
            write(*,"(/,a)") " 2D periodic boundary condition is enabled (real-space lattice summation)"
        else if (ifPBC==1) then
            write(*,"(/,a)") " 1D periodic boundary condition is enabled (real-space lattice summation)"
        end if

        write(*,*) "Calculating EEQBC charges..."
        call calcEEQBC_core(ncenter,eleidx,xyz_bohr,nelesupp,chiparm,etaparm,radparm,&
        kcnchiparm,kqchiparm,kqetaparm,capparm,rcovparm,avgcnparm,enparm,&
        chgnet,ifPBC,cellv,nthreads,qarr,rlambda,ierr)

        if (ierr==2) then
            write(*,*) "Error: Overlapping atoms detected (interatomic distance < 1E-6 Bohr)!"
            cycle EEQBCcyc
        else if (ierr==3) then
            write(*,*) "Error: Linear system solver (DGESV) failed (singular matrix)!"
            cycle EEQBCcyc
        else if (ierr==5) then
            write(*,*) "Error: Invalid or degenerate periodic cell vectors!"
            cycle EEQBCcyc
        end if

        write(*,*)
        write(*,*) "   Atom      EEQBC charge"
        do iatm=1,ncenter
            write(*,"(i6,'(',a2,')',f15.8)") iatm,a(iatm)%name,qarr(iatm)
        end do
        write(*,"(/,' Sum of atomic charges:',f14.8)") sum(qarr(:))
        write(*,"(' Lagrange multiplier (electronegativity shift):',f12.6,' a.u.')") rlambda
        if (ifPBC==0.and.abs(chgnet)<1D-6) then
            dipvec(1)=sum(qarr(:)*xyz_bohr(1,:))
            dipvec(2)=sum(qarr(:)*xyz_bohr(2,:))
            dipvec(3)=sum(qarr(:)*xyz_bohr(3,:))
            dipnorm=sqrt(sum(dipvec(:)**2))*au2debye
            write(*,"(' Dipole moment (X/Y/Z):',3f10.4,' Debye   Total:',f10.4,' Debye')") &
            dipvec(:)*au2debye,dipnorm
        end if
        if (allocated(frag1)) then
            write(*,"(' Fragment charge:',f14.8)") sum(qarr(frag1))
        end if
        call outatmchg(10,qarr(:))
    end if
end do EEQBCcyc
end subroutine


!!---- Core computational engine for original EEQBC (Z = 1..103)
!! Supports isolated (ifpbc_in=0) and 1D/2D/3D periodic systems (ifpbc_in=1,2,3).
!! Reuses solve_QEq_system for the (N+1)x(N+1) linear solve and invmatsub_3x3 for PBC cell metrics.
!! ierr=0: success; 2: overlapping atoms; 3: singular linear system; 5: invalid periodic cell vectors
subroutine calcEEQBC_core(natm,eleidx,xyz_bohr,maxele,chiparm,etaparm,radparm,&
kcnchiparm,kqchiparm,kqetaparm,capparm,rcovparm,avgcnparm,enparm,&
chgnet,ifpbc_in,cellv,nthr,qarr,rlambda,ierr)
use util,only:invmatsub_3x3
!$ use omp_lib
implicit none
integer,intent(in) :: natm,maxele,ifpbc_in,nthr
integer,intent(in) :: eleidx(natm)
real*8,intent(in) :: xyz_bohr(3,natm),cellv(3,3),chgnet
real*8,intent(in) :: chiparm(maxele),etaparm(maxele),radparm(maxele)
real*8,intent(in) :: kcnchiparm(maxele),kqchiparm(maxele),kqetaparm(maxele)
real*8,intent(in) :: capparm(maxele),rcovparm(maxele),avgcnparm(maxele),enparm(maxele)
real*8,intent(out) :: qarr(natm),rlambda
integer,intent(out) :: ierr

real*8,external :: eeqbc_rvdw
real*8,parameter :: kcnrad=0.14D0,kbc=0.60D0,cn_exp=2.0D0,norm_exp=0.75D0
real*8,parameter :: rcut_cn=25.0D0,rcut_cn2=625.0D0
real*8,parameter :: sqrt2pi=0.79788456080286535588D0 !sqrt(2/pi)
real*8,parameter :: invsqrt2=0.70710678118654752440D0

integer i,j,iL,nL,iL0,iz,jz,noverlap,nclamped,isolerr,nthr_use,tid
real*8 cn(natm),qloc(natm),rad_eff(natm),eta_eff(natm),chi_tmp(natm)
real*8 cdiag(natm),bvec(natm),aii_img(natm),atmqmin(natm),atmqmax(natm)
real*8 cellv_eff(3,3),Hinv(3,3),hperp(3),u1(3),d0(3),ds(3),rij(3),dv(3)
real*8 rvdw_max,rcut_bc,rcut_pair2,rc,inv_rcn,den,r2,r,cf
real*8 rvdw,gam,cap_ij,cpair,c_sum,a_sum,dchi,chieq
logical clamped(natm),elem_present(103)
real*8,allocatable :: Amat(:,:),sfrac(:,:),Lvec(:,:),buf_thr(:,:,:)

ierr=0
qarr=0D0
rlambda=0D0
atmqmin=-14D0
atmqmax=14D0

if (ifpbc_in==0.and.natm==1) then
    qarr(1)=chgnet
    rlambda=-chgnet
    return
end if

!Build real-space lattice vectors (nL=1 with zero shift for isolated systems)
if (ifpbc_in==0) then
    nL=1
    iL0=1
    allocate(Lvec(3,1))
    Lvec=0D0
    rcut_bc=rcut_cn
else
    elem_present=.false.
    do i=1,natm
        elem_present(eleidx(i))=.true.
    end do
    rvdw_max=0D0
    do iz=1,103
        if (.not.elem_present(iz)) cycle
        do jz=iz,103
            if (.not.elem_present(jz)) cycle
            rvdw=eeqbc_rvdw(iz,jz)
            if (rvdw>rvdw_max) rvdw_max=rvdw
        end do
    end do
    rcut_bc=max(rcut_cn,11.0D0*rvdw_max)
    call eeqbc_build_lvec(ifpbc_in,cellv,rcut_bc,cellv_eff,Hinv,hperp,u1,Lvec,nL,iL0,ierr)
    if (ierr/=0) then
        if (allocated(Lvec)) deallocate(Lvec)
        return
    end if
    if (ifpbc_in>=2) then
        allocate(sfrac(3,natm))
        do i=1,natm
            sfrac(:,i)=matmul(Hinv,xyz_bohr(:,i))
        end do
    end if
end if

!Pass 1: Error-function coordination numbers (CN) and EN-weighted local charges (qloc)
nthr_use=1
!$ nthr_use=max(1,nthr)
allocate(buf_thr(natm,2,nthr_use))
buf_thr=0D0
noverlap=0
!$OMP parallel do shared(buf_thr,natm,eleidx,xyz_bohr,rcovparm,enparm,ifpbc_in,cellv_eff,&
!$OMP hperp,u1,sfrac,Lvec,nL,iL0) &
!$OMP private(tid,i,j,iL,iz,jz,d0,ds,rij,dv,rc,inv_rcn,den,r2,r,cf) &
!$OMP reduction(+:noverlap) schedule(dynamic) num_threads(nthr_use)
do i=1,natm
    tid=1
    !$ tid=omp_get_thread_num()+1
    iz=eleidx(i)
    if (ifpbc_in>0) then
        rc=2D0*rcovparm(iz)
        inv_rcn=1D0/(rc**norm_exp)
        do iL=1,nL
            if (iL==iL0) cycle
            r2=sum(Lvec(:,iL)**2)
            if (r2<1D-12) then
                noverlap=noverlap+1
                cycle
            end if
            if (r2<=rcut_cn2) then
                r=sqrt(r2)
                buf_thr(i,1,tid)=buf_thr(i,1,tid)+0.5D0*(1D0+erf(-cn_exp*(r-rc)*inv_rcn))
            end if
        end do
    end if
    do j=i+1,natm
        jz=eleidx(j)
        if (ifpbc_in==0) then
            d0=xyz_bohr(:,j)-xyz_bohr(:,i)
        else if (ifpbc_in>=2) then
            ds=sfrac(:,j)-sfrac(:,i)
            ds(1)=ds(1)-dble(nint(ds(1)))
            ds(2)=ds(2)-dble(nint(ds(2)))
            if (ifpbc_in==3) ds(3)=ds(3)-dble(nint(ds(3)))
            d0=ds(1)*cellv_eff(:,1)+ds(2)*cellv_eff(:,2)+ds(3)*cellv_eff(:,3)
        else
            rij=xyz_bohr(:,j)-xyz_bohr(:,i)
            d0=rij-dble(nint(dot_product(rij,u1)/hperp(1)))*cellv_eff(:,1)
        end if
        rc=rcovparm(iz)+rcovparm(jz)
        inv_rcn=1D0/(rc**norm_exp)
        den=enparm(jz)-enparm(iz)
        do iL=1,nL
            dv=d0+Lvec(:,iL)
            r2=sum(dv**2)
            if (r2<1D-12) then
                noverlap=noverlap+1
                cycle
            end if
            if (r2<=rcut_cn2) then
                r=sqrt(r2)
                cf=0.5D0*(1D0+erf(-cn_exp*(r-rc)*inv_rcn))
                buf_thr(i,1,tid)=buf_thr(i,1,tid)+cf
                buf_thr(j,1,tid)=buf_thr(j,1,tid)+cf
                buf_thr(i,2,tid)=buf_thr(i,2,tid)+den*cf
                buf_thr(j,2,tid)=buf_thr(j,2,tid)-den*cf
            end if
        end do
    end do
end do
!$OMP end parallel do

if (noverlap>0) then
    deallocate(Lvec,buf_thr)
    if (allocated(sfrac)) deallocate(sfrac)
    ierr=2
    return
end if

cn=0D0; qloc=0D0
do tid=1,nthr_use
    cn=cn+buf_thr(:,1,tid)
    qloc=qloc+buf_thr(:,2,tid)
end do
qloc(:)=qloc(:)+chgnet/dble(natm)

!Compute environment-dependent atomic widths, hardnesses, and base electronegativities
do i=1,natm
    iz=eleidx(i)
    rad_eff(i)=radparm(iz)*(1D0-kcnrad*cn(i)/(avgcnparm(iz)**norm_exp))
    eta_eff(i)=etaparm(iz)+kqetaparm(iz)*qloc(i)
    chi_tmp(i)=-chiparm(iz)+kcnchiparm(iz)*cn(i)+kqchiparm(iz)*qloc(i)
end do

!Pass 2: Assemble symmetric EEQBC matrix A and RHS vector b = C*chi (without storing C)
allocate(Amat(natm,natm))
Amat=0D0
buf_thr=0D0
aii_img=0D0
!$OMP parallel do shared(Amat,aii_img,buf_thr,natm,eleidx,xyz_bohr,capparm,rad_eff,chi_tmp,&
!$OMP ifpbc_in,cellv_eff,hperp,u1,sfrac,Lvec,nL,iL0) &
!$OMP private(tid,i,j,iL,iz,jz,d0,ds,rij,dv,rvdw,rcut_pair2,gam,cap_ij,r2,r,cpair,c_sum,a_sum,dchi) &
!$OMP schedule(dynamic) num_threads(nthr_use)
do i=1,natm
    tid=1
    !$ tid=omp_get_thread_num()+1
    iz=eleidx(i)
    if (ifpbc_in>0) then
        rvdw=eeqbc_rvdw(iz,iz)
        rcut_pair2=(11.0D0*rvdw)**2
        gam=invsqrt2/rad_eff(i)
        cap_ij=capparm(iz)
        c_sum=0D0
        a_sum=0D0
        do iL=1,nL
            if (iL==iL0) cycle
            r2=sum(Lvec(:,iL)**2)
            if (r2>rcut_pair2.or.r2<1D-12) cycle
            r=sqrt(r2)
            cpair=cap_ij*0.5D0*(1D0+erf(-kbc*(r-rvdw)/rvdw))
            c_sum=c_sum+cpair
            a_sum=a_sum-cpair*erf(gam*r)/r
        end do
        buf_thr(i,1,tid)=buf_thr(i,1,tid)+c_sum
        aii_img(i)=a_sum
    end if
    do j=i+1,natm
        jz=eleidx(j)
        if (ifpbc_in==0) then
            d0=xyz_bohr(:,j)-xyz_bohr(:,i)
        else if (ifpbc_in>=2) then
            ds=sfrac(:,j)-sfrac(:,i)
            ds(1)=ds(1)-dble(nint(ds(1)))
            ds(2)=ds(2)-dble(nint(ds(2)))
            if (ifpbc_in==3) ds(3)=ds(3)-dble(nint(ds(3)))
            d0=ds(1)*cellv_eff(:,1)+ds(2)*cellv_eff(:,2)+ds(3)*cellv_eff(:,3)
        else
            rij=xyz_bohr(:,j)-xyz_bohr(:,i)
            d0=rij-dble(nint(dot_product(rij,u1)/hperp(1)))*cellv_eff(:,1)
        end if
        rvdw=eeqbc_rvdw(iz,jz)
        rcut_pair2=(11.0D0*rvdw)**2
        gam=1D0/sqrt(rad_eff(i)**2+rad_eff(j)**2)
        cap_ij=sqrt(capparm(iz)*capparm(jz))
        c_sum=0D0
        a_sum=0D0
        do iL=1,nL
            dv=d0+Lvec(:,iL)
            r2=sum(dv**2)
            if (ifpbc_in>0.and.r2>rcut_pair2) cycle
            if (r2<1D-12) cycle
            r=sqrt(r2)
            cpair=cap_ij*0.5D0*(1D0+erf(-kbc*(r-rvdw)/rvdw))
            c_sum=c_sum+cpair
            a_sum=a_sum-cpair*erf(gam*r)/r
        end do
        Amat(i,j)=a_sum
        Amat(j,i)=a_sum
        buf_thr(i,1,tid)=buf_thr(i,1,tid)+c_sum
        buf_thr(j,1,tid)=buf_thr(j,1,tid)+c_sum
        dchi=chi_tmp(i)-chi_tmp(j)
        buf_thr(i,2,tid)=buf_thr(i,2,tid)+c_sum*dchi
        buf_thr(j,2,tid)=buf_thr(j,2,tid)-c_sum*dchi
    end do
end do
!$OMP end parallel do

cdiag=0D0; bvec=0D0
do tid=1,nthr_use
    cdiag=cdiag+buf_thr(:,1,tid)
    bvec=bvec+buf_thr(:,2,tid)
end do
deallocate(buf_thr)

do i=1,natm
    Amat(i,i)=1D0+cdiag(i)*(eta_eff(i)+sqrt2pi/rad_eff(i))+aii_img(i)
end do

!Solve A*q + lambda*1 = b, sum(q) = chgnet by reusing solve_QEq_system (chi_eq = -lambda)
bvec=-bvec
call solve_QEq_system(natm,Amat,bvec,atmqmin,atmqmax,chgnet,0,qarr,chieq,clamped,nclamped,isolerr)
if (isolerr/=0) then
    ierr=3
else
    rlambda=-chieq
end if

deallocate(Amat,Lvec)
if (allocated(sfrac)) deallocate(sfrac)

contains

subroutine eeqbc_build_lvec(ipbc,cellv_in,rcut_in,ceff,Hinv_o,hperp_o,u1_o,Lv,nLv,iL0_o,ier)
integer,intent(in) :: ipbc
real*8,intent(in) :: cellv_in(3,3),rcut_in
real*8,intent(out) :: ceff(3,3),Hinv_o(3,3),hperp_o(3),u1_o(3)
real*8,allocatable,intent(out) :: Lv(:,:)
integer,intent(out) :: nLv,iL0_o,ier

real*8 a1(3),a2(3),a3(3),c12(3),dv_l(3),detH,area,alen,rcutL,rcutL2
integer m1,m2,m3,n1,n2,n3,idxL

ier=0; ceff=0D0; Hinv_o=0D0; hperp_o=1D0; u1_o=0D0; nLv=0; iL0_o=0

if (ipbc==3) then
    ceff=cellv_in
    call invmatsub_3x3(ceff,Hinv_o,detH)
    if (abs(detH)<1D-8) then
        ier=5; return
    end if
    hperp_o(1)=1D0/sqrt(sum(Hinv_o(1,:)**2))
    hperp_o(2)=1D0/sqrt(sum(Hinv_o(2,:)**2))
    hperp_o(3)=1D0/sqrt(sum(Hinv_o(3,:)**2))
    m1=ceiling(rcut_in/hperp_o(1)+0.5D0)
    m2=ceiling(rcut_in/hperp_o(2)+0.5D0)
    m3=ceiling(rcut_in/hperp_o(3)+0.5D0)
    rcutL=rcut_in+0.5D0*(sqrt(sum(ceff(:,1)**2))+sqrt(sum(ceff(:,2)**2))+sqrt(sum(ceff(:,3)**2)))
else if (ipbc==2) then
    a1=cellv_in(:,1); a2=cellv_in(:,2)
    c12(1)=a1(2)*a2(3)-a1(3)*a2(2)
    c12(2)=a1(3)*a2(1)-a1(1)*a2(3)
    c12(3)=a1(1)*a2(2)-a1(2)*a2(1)
    area=sqrt(sum(c12**2))
    if (area<1D-8) then
        ier=5; return
    end if
    ceff(:,1)=a1; ceff(:,2)=a2; ceff(:,3)=c12/area
    call invmatsub_3x3(ceff,Hinv_o,detH)
    if (abs(detH)<1D-8) then
        ier=5; return
    end if
    hperp_o(1)=1D0/sqrt(sum(Hinv_o(1,:)**2))
    hperp_o(2)=1D0/sqrt(sum(Hinv_o(2,:)**2))
    m1=ceiling(rcut_in/hperp_o(1)+0.5D0)
    m2=ceiling(rcut_in/hperp_o(2)+0.5D0)
    m3=0
    rcutL=rcut_in+0.5D0*(sqrt(sum(a1**2))+sqrt(sum(a2**2)))
else if (ipbc==1) then
    a1=cellv_in(:,1)
    alen=sqrt(sum(a1**2))
    if (alen<1D-6) then
        ier=5; return
    end if
    ceff(:,1)=a1; hperp_o(1)=alen; u1_o=a1/alen
    m1=ceiling(rcut_in/alen+0.5D0); m2=0; m3=0
    rcutL=rcut_in+0.5D0*alen
else
    ier=5; return
end if

a1=ceff(:,1); a2=ceff(:,2); a3=ceff(:,3)
rcutL2=rcutL*rcutL
do n1=-m1,m1
    do n2=-m2,m2
        do n3=-m3,m3
            dv_l=dble(n1)*a1+dble(n2)*a2+dble(n3)*a3
            if (sum(dv_l**2)<=rcutL2) nLv=nLv+1
        end do
    end do
end do
allocate(Lv(3,nLv))
idxL=0
do n1=-m1,m1
    do n2=-m2,m2
        do n3=-m3,m3
            dv_l=dble(n1)*a1+dble(n2)*a2+dble(n3)*a3
            if (sum(dv_l**2)<=rcutL2) then
                idxL=idxL+1
                Lv(:,idxL)=dv_l
                if (n1==0.and.n2==0.and.n3==0) iL0_o=idxL
            end if
        end do
    end do
end do
end subroutine

end subroutine


!!---- Generate built-in EEQBC element parameters (Z = 1..103)
!! Taken from grimme-lab/multicharge (eeqbc2025.f90, param.f90) and mctc-lib (paulingen.f90).
subroutine genEEQBCparm(chiparm,etaparm,radparm,kcnchiparm,kqchiparm,kqetaparm,&
capparm,rcovparm,avgcnparm,enparm)
use defvar
implicit none
real*8,intent(out) :: chiparm(nelesupp),etaparm(nelesupp),radparm(nelesupp)
real*8,intent(out) :: kcnchiparm(nelesupp),kqchiparm(nelesupp),kqetaparm(nelesupp)
real*8,intent(out) :: capparm(nelesupp),rcovparm(nelesupp),avgcnparm(nelesupp),enparm(nelesupp)

real*8,parameter :: chi_init(103)=(/ &
    1.7500687479D0,0.7992983109D0,0.8817302909D0,1.2122559922D0,1.4042606312D0,1.7373300176D0, &
    1.9224220861D0,2.0295674708D0,2.0914017724D0,0.2783743672D0,0.7909141712D0,0.9333749946D0, &
    1.1280735350D0,1.3504642320D0,1.7084529806D0,1.9657999323D0,1.8796814465D0,0.8120477849D0, &
    0.6229777212D0,0.8955669337D0,0.8887941055D0,0.9249293933D0,0.8910306356D0,0.8730274586D0, &
    1.0692963783D0,1.1430792497D0,1.2352658732D0,1.2511161359D0,1.0995052580D0,1.0059572004D0, &
    1.0390725738D0,1.2885924052D0,1.4638654613D0,1.7797597799D0,1.6400765990D0,0.8859889377D0, &
    0.5142094052D0,0.8785352464D0,0.9716967887D0,0.8109573582D0,0.9361297862D0,0.9872048394D0, &
    1.1290914832D0,1.0416755409D0,1.1579060755D0,1.1371382461D0,1.1490154759D0,1.0811257447D0, &
    1.0201038561D0,1.2317318949D0,1.2546053590D0,1.6136334955D0,1.5949826440D0,0.8548714270D0, &
    0.5116591821D0,0.8221154800D0,0.8992637384D0,0.7835477700D0,0.6865502434D0,0.6063027416D0, &
    0.5428052646D0,0.4960578124D0,0.4660603851D0,0.4528129826D0,0.4563156049D0,0.4765682521D0, &
    0.5135709241D0,0.5673236209D0,0.6378263425D0,0.7250790890D0,0.8290818603D0,0.8697550816D0, &
    1.0442533196D0,1.1429836348D0,1.1622493128D0,1.2650483683D0,1.2650500943D0,1.3607929134D0, &
    1.3186071563D0,1.0545750683D0,0.9074468503D0,1.0892548243D0,1.1983441731D0,1.3955974910D0, &
    1.6266506350D0,0.9802627692D0,0.4952498716D0,0.7903508991D0,0.7482689572D0,0.8666000614D0, &
    0.8153381406D0,0.7700731721D0,0.7308051560D0,0.6975340922D0,0.6702599807D0,0.6489828216D0, &
    0.6337026148D0,0.6244193604D0,0.6211330583D0,0.6238437086D0,0.6325513112D0,0.6472558662D0, &
    0.6679573735D0 /)
real*8,parameter :: eta_init(103)=(/ &
    0.3572813340D0,14.1713349136D0,-0.0335574715D0,-2.2617753890D0,-2.9993990603D0,-2.8456422314D0, &
    -2.2316836385D0,-0.9048085573D0,-3.3402942035D0,11.6677100883D0,0.0461110187D0,-0.1623149426D0, &
    -0.1976009198D0,-3.6156182254D0,-4.8040123811D0,-5.8989254120D0,-1.7918672558D0,3.2077831067D0, &
    0.4598658365D0,-0.3196730368D0,-0.0066012997D0,-0.0650415781D0,0.0116105065D0,-0.2020240365D0, &
    -0.0451985500D0,-0.8983846024D0,-0.5087624261D0,-0.9360254729D0,-0.3137611925D0,0.3714666864D0, &
    -0.5637510788D0,-1.5811888792D0,-2.5680164043D0,-3.3791525742D0,-0.9039263250D0,2.6191171553D0, &
    0.4517188832D0,-0.4737572247D0,-0.3291918172D0,-0.0641706161D0,-0.4365721167D0,-0.1388382729D0, &
    0.0445179428D0,-0.3077776724D0,-0.1421769591D0,-0.3718332953D0,-0.9003899901D0,-0.5034953355D0, &
    -0.3154724874D0,-1.2061278491D0,-1.0351395610D0,-2.4727516433D0,-0.5377076044D0,2.1647776210D0, &
    0.3592585022D0,-0.6373016543D0,-0.1481956999D0,-0.4595916155D0,-0.6048435529D0,-0.7208619618D0, &
    -0.8076468424D0,-0.8651981945D0,-0.8935160183D0,-0.8926003136D0,-0.8624510805D0,-0.8030683191D0, &
    -0.7144520292D0,-0.5966022109D0,-0.4495188642D0,-0.2732019891D0,-0.0676515856D0,-0.1339322663D0, &
    -0.7103642117D0,-0.1700796179D0,-0.1362891699D0,-1.0705189016D0,-0.8229572159D0,-1.3207540081D0, &
    -2.0554362750D0,-0.2654477885D0,-0.0736143849D0,-1.1221956034D0,-0.1821999108D0,-0.7727065022D0, &
    -0.4699768943D0,0.6377347433D0,0.4140010159D0,-0.2353223377D0,-0.1309097826D0,0.1881855179D0, &
    0.2007222471D0,0.1912792246D0,0.1598564505D0,0.1064539248D0,0.0310716475D0,-0.0662903814D0, &
    -0.1856321619D0,-0.3269536941D0,-0.4902549779D0,-0.6755360133D0,-0.8827968003D0,-1.1120373389D0, &
    -1.3632576292D0 /)
real*8,parameter :: rad_init(103)=(/ &
    0.4537866920D0,0.8971879958D0,0.3987756594D0,0.2435934990D0,0.2119711703D0,0.2064066867D0, &
    0.2398313485D0,0.3482853216D0,0.1479057386D0,1.4433940527D0,0.6317031456D0,0.7152255265D0, &
    0.6920759433D0,0.1952261525D0,0.1478738486D0,0.1173410276D0,0.2188836429D0,0.7265491450D0, &
    1.0062576628D0,0.6529550574D0,1.0787300626D0,1.0194369772D0,0.7673907688D0,0.8234907812D0, &
    0.7956000862D0,0.4194926962D0,0.6577871621D0,0.4350022430D0,0.5436327263D0,1.2387687941D0, &
    0.5125789654D0,0.3834386963D0,0.2781070074D0,0.2053677667D0,0.3191301456D0,3.4957602962D0, &
    0.8847073217D0,0.6739335178D0,0.8092111775D0,0.8229663676D0,0.7341667740D0,0.8802988629D0, &
    1.1234870897D0,0.5654595735D0,0.7749739189D0,0.6091511140D0,0.4788100227D0,0.6104947355D0, &
    0.6518973596D0,0.4348284778D0,0.4885595700D0,0.2660054523D0,0.4274914591D0,2.3114324559D0, &
    0.9734795056D0,0.6329900422D0,1.0109847900D0,0.6287499845D0,0.5401093486D0,0.4679527826D0, &
    0.4122802864D0,0.3730918601D0,0.3503875036D0,0.3441672169D0,0.3544310001D0,0.3811788531D0, &
    0.4244107759D0,0.4841267686D0,0.5603268311D0,0.6530109634D0,0.7621791656D0,1.0577606985D0, &
    0.6844888492D0,0.9102124518D0,0.8550543040D0,0.4138761210D0,0.5593056202D0,0.3751752813D0, &
    0.2949155601D0,0.6769971683D0,0.7124606732D0,0.4519163133D0,1.0405678353D0,0.6688421527D0, &
    0.4838599292D0,0.9792188430D0,0.8793273061D0,0.8333325045D0,0.8202868436D0,1.7807640816D0, &
    1.5641357264D0,1.3644976007D0,1.1818497047D0,1.0161920382D0,0.8675246014D0,0.7358473941D0, &
    0.6211604164D0,0.5234636683D0,0.4427571498D0,0.3790408609D0,0.3323148016D0,0.3025789719D0, &
    0.2898333718D0 /)
real*8,parameter :: kcnchi_init(103)=(/ &
    1.3415783494D0,2.4226307746D0,0.0910702713D0,-0.2802662922D0,-0.0464303067D0,0.3049790613D0, &
    0.5014914830D0,0.7131712513D0,1.5978006993D0,4.6934800245D0,-0.2311835622D0,-0.5722047540D0, &
    -0.1872404228D0,0.1355861183D0,0.5037598487D0,0.8257488249D0,1.5828922925D0,5.6324196990D0, &
    -1.3574661808D0,-0.7114730764D0,-0.8412840531D0,-0.8100781799D0,-0.7321477749D0,-0.5690936866D0, &
    -0.7978421025D0,-0.7081664947D0,-0.5311094926D0,-0.5561735098D0,0.1043470768D0,-0.2459258932D0, &
    -0.2244771250D0,0.0378446029D0,0.2939641775D0,0.7336233202D0,1.1960377617D0,1.5974038323D0, &
    -0.5630850954D0,-1.1059510466D0,-0.7830773028D0,-0.9114834757D0,-0.4093603622D0,-0.2717170095D0, &
    -0.4691579275D0,-0.2257381361D0,-0.1375984198D0,0.3330053570D0,0.0221109296D0,-0.0920402467D0, &
    -0.3096506887D0,0.0088013637D0,0.0730363100D0,0.4356094483D0,1.0199146044D0,1.0092039203D0, &
    -0.7528024837D0,-1.1365506475D0,-0.9661197708D0,-1.1514088354D0,-1.1092964223D0,-1.0718762355D0, &
    -1.0391482749D0,-1.0111125406D0,-0.9877690325D0,-0.9691177507D0,-0.9551586951D0,-0.9458918658D0, &
    -0.9413172627D0,-0.9414348859D0,-0.9462447354D0,-0.9557468111D0,-0.9699411130D0,-0.9467711075D0, &
    -0.5854657957D0,-0.1956906192D0,-0.3841246137D0,-0.2184058724D0,-0.2071244723D0,0.1769757167D0, &
    0.5363613694D0,0.0342662426D0,-0.5074824777D0,-0.0048092213D0,-0.0546120433D0,0.0560290491D0, &
    0.8822097689D0,0.9546406691D0,-1.8612818673D0,-1.2559850201D0,-0.8232940275D0,-0.7432092987D0, &
    -0.9259469469D0,-1.0588247895D0,-1.1418428264D0,-1.1750010577D0,-1.1582994833D0,-1.0917381033D0, &
    -0.9753169176D0,-0.8090359263D0,-0.5928951293D0,-0.3268945267D0,-0.0110341184D0,0.3546860955D0, &
    0.7702661151D0 /)
real*8,parameter :: kqchi_init(103)=(/ &
    0.7122604774D0,-1.7351284097D0,3.0089829052D0,2.1166762050D0,1.5179774898D0,1.2180269092D0, &
    1.0873609014D0,0.8994075937D0,0.1658248786D0,-2.5747028940D0,3.1762170214D0,2.3987338612D0, &
    2.2469063726D0,1.5639940746D0,1.2412557993D0,1.6283237163D0,1.5628790844D0,-0.9249536928D0, &
    3.0733040004D0,2.7596745507D0,2.9366708989D0,2.7004746183D0,2.2295030415D0,2.0304690076D0, &
    1.9683561829D0,2.2302711526D0,1.8504904266D0,2.0575510119D0,2.2756603413D0,2.2094576537D0, &
    2.1544064368D0,1.9327504630D0,1.4451438826D0,1.4813741556D0,2.0308095325D0,0.4032186085D0, &
    3.6036894994D0,2.6513413398D0,2.6634586616D0,2.3940154835D0,2.3527262731D0,2.0735381213D0, &
    1.7234564437D0,2.2302635382D0,2.1871313764D0,1.8061408427D0,1.9051691947D0,2.0424482278D0, &
    2.8036578365D0,2.0783981020D0,2.0481231960D0,1.8544101088D0,2.1888387015D0,0.5779869189D0, &
    3.2064625646D0,2.7406551784D0,2.5529621630D0,2.5391757608D0,2.4348800350D0,2.3484586230D0, &
    2.2799115250D0,2.2292387408D0,2.1964402705D0,2.1815161141D0,2.1844662716D0,2.2052907430D0, &
    2.2439895282D0,2.3005626274D0,2.3750100404D0,2.4673317674D0,2.5775278082D0,2.6463737671D0, &
    2.3987259080D0,2.0862161326D0,1.8045334538D0,2.0382923920D0,1.6579982531D0,1.8353080915D0, &
    1.8450710788D0,1.5696036105D0,2.8136219641D0,2.3784572290D0,1.9914691678D0,1.8625351100D0, &
    2.1579257719D0,0.6206683275D0,3.5103871382D0,2.7327597379D0,2.7369312006D0,2.6004448612D0, &
    2.7011486104D0,2.7879694953D0,2.8609075157D0,2.9199626718D0,2.9651349636D0,2.9964243909D0, &
    3.0138309539D0,3.0173546524D0,3.0069954867D0,2.9827534565D0,2.9446285619D0,2.8926208030D0, &
    2.8267301797D0 /)
real*8,parameter :: kqeta_init(103)=(/ &
    1.8222099473D0,-0.2575679643D0,0.4393826724D0,1.1102162003D0,1.2310070946D0,0.9818102022D0, &
    0.1502230497D0,0.4134119032D0,2.5030512016D0,-0.4998596384D0,2.1023399046D0,1.1266337899D0, &
    1.3785272689D0,0.9471745876D0,1.6601128471D0,-0.0156796346D0,0.6525286877D0,-2.8148211211D0, &
    1.8730352397D0,0.4148795713D0,1.9811917137D0,1.3666346630D0,0.4773540249D0,0.6660383739D0, &
    0.4949831426D0,0.9260098769D0,1.4071496248D0,0.7430722161D0,1.4792830405D0,1.4211880229D0, &
    0.6613271421D0,1.3109487181D0,0.9539967321D0,0.0441858334D0,0.8506553360D0,-0.7778128954D0, &
    2.4456255294D0,0.6279760783D0,0.8504097502D0,0.1275277215D0,1.0244946467D0,0.3991961865D0, &
    0.3007399180D0,0.8892405348D0,1.0358999274D0,0.5910349581D0,1.3306044793D0,1.0116510919D0, &
    1.2017335753D0,1.0749481071D0,1.5278450966D0,0.3830852785D0,0.8039617911D0,-1.6689377641D0, &
    1.3153512507D0,0.6850807472D0,0.4068053082D0,0.2805275842D0,0.2612355874D0,0.2457254002D0, &
    0.2339970224D0,0.2260504541D0,0.2218856952D0,0.2215027459D0,0.2249016061D0,0.2320822757D0, &
    0.2430447548D0,0.2577890434D0,0.2763151415D0,0.2986230491D0,0.3247127662D0,0.9329386915D0, &
    1.1124975975D0,0.3105056463D0,0.2119489274D0,0.3490965682D0,0.9303004996D0,0.6578893166D0, &
    0.7625190003D0,0.6067448860D0,1.1098111282D0,0.9571986961D0,1.4674965889D0,0.7713149335D0, &
    0.5513455799D0,-0.7227615433D0,1.2895674764D0,0.5960416182D0,0.1671277145D0,0.1575313114D0, &
    0.2863965715D0,0.4002506248D0,0.4990934714D0,0.5829251111D0,0.6517455441D0,0.7055547703D0, &
    0.7443527897D0,0.7681396024D0,0.7769152082D0,0.7706796073D0,0.7494327996D0,0.7131747852D0, &
    0.6619055639D0 /)
real*8,parameter :: cap_init(103)=(/ &
    3.4358731613D0,0.2563012350D0,1.7336935111D0,1.4252599447D0,1.9821377790D0,7.9575330990D0, &
    5.2650283958D0,5.3394223720D0,4.7702507597D0,0.5095753028D0,5.7961811482D0,2.8738819069D0, &
    1.5730116016D0,0.7813507196D0,1.0337776163D0,1.4123845734D0,3.0340296817D0,0.5326667425D0, &
    6.4794438076D0,4.1572236543D0,2.6197028418D0,1.9926557922D0,1.4258893003D0,3.4184301443D0, &
    3.1337436912D0,4.5345735628D0,6.3426635435D0,4.8622181062D0,3.9658581319D0,2.4205042838D0, &
    2.0153453160D0,1.3655709456D0,1.0879161652D0,0.8125045161D0,3.4331186365D0,1.1410555369D0, &
    5.3302096260D0,8.9866820455D0,8.0879982654D0,1.3505819625D0,1.9761405818D0,4.8306789723D0, &
    2.6167089975D0,4.9413659163D0,5.5889636514D0,3.7289038580D0,2.2978010245D0,2.9915912946D0, &
    3.2084006372D0,2.4592286766D0,1.0482227697D0,1.4124670516D0,2.0699368746D0,2.3426022325D0, &
    4.9766316345D0,4.7445931148D0,7.6556126582D0,2.2792827162D0,2.2265798615D0,2.2270872929D0, &
    2.2808050104D0,2.3877330140D0,2.5478713036D0,2.7612198793D0,3.0277787411D0,3.3475478889D0, &
    3.7205273228D0,4.1467170428D0,4.6261170489D0,5.1587273410D0,5.7445479192D0,1.9450532464D0, &
    1.2082681633D0,5.4761913827D0,2.8688258387D0,3.4269533511D0,1.2827929585D0,4.2446334525D0, &
    8.5466705292D0,2.7030553995D0,1.7482905639D0,4.5652515937D0,2.0750200204D0,2.1042278455D0, &
    2.9249818593D0,1.1606670882D0,5.1339954989D0,5.4015367551D0,1.5278253705D0,0.7201439348D0, &
    0.8778110607D0,1.0152634518D0,1.1325011080D0,1.2295240293D0,1.3063322158D0,1.3629256675D0, &
    1.3993043843D0,1.4154683662D0,1.4114176133D0,1.3871521256D0,1.3426719030D0,1.2779769455D0, &
    1.1930672532D0 /)
real*8,parameter :: rcov_init(103)=0.5D0*(/ &
    1.1980006149D0,2.2610217725D0,2.3787175190D0,2.4632164676D0,2.4613895807D0,2.6763007964D0, &
    2.7655085211D0,2.6466398902D0,2.0647114131D0,2.2964278893D0,3.0473595746D0,3.3597126173D0, &
    2.9413551863D0,3.3593150082D0,3.7124038217D0,3.7950496861D0,3.6218412465D0,2.3368507550D0, &
    3.2678005729D0,2.6934639460D0,3.0942813806D0,3.1994190934D0,3.1865351525D0,3.0245247746D0, &
    2.9516405455D0,2.7967091405D0,2.8624752847D0,2.9325871383D0,2.8750457420D0,3.2880254556D0, &
    3.4129389757D0,3.5547538315D0,3.8824044195D0,4.1349986852D0,3.9489265588D0,3.6264077864D0, &
    3.8936921777D0,3.5213571939D0,3.2417303558D0,3.5464510864D0,3.6460575764D0,3.4102131328D0, &
    3.4469009914D0,3.3043609242D0,3.3574938698D0,3.4236287446D0,3.6341385880D0,3.8313216784D0, &
    3.8271624151D0,4.1254263093D0,3.9895425056D0,4.5341418141D0,4.6758001321D0,4.3188262237D0, &
    2.8314213049D0,4.8914010315D0,3.6004533315D0,2.8758092017D0,2.9967129499D0,3.1042023757D0, &
    3.1982774792D0,3.2789382603D0,3.3461847191D0,3.4000168555D0,3.4404346695D0,3.4674381612D0, &
    3.4810273305D0,3.4812021775D0,3.4679627021D0,3.4413089043D0,3.4012407842D0,3.5004027339D0, &
    3.6576246465D0,3.2722427492D0,3.4847840299D0,3.3869572767D0,3.4600493844D0,3.5857257632D0, &
    3.5138481825D0,4.0752898970D0,4.2705802544D0,4.3281934906D0,4.0616856521D0,4.3269140322D0, &
    4.7950102995D0,4.0621301306D0,4.7045604278D0,4.3693314868D0,3.2349557337D0,2.0334056417D0, &
    2.5551666814D0,3.0015806363D0,3.3726475065D0,3.6683672921D0,3.8887399930D0,4.0337656091D0, &
    4.1034441406D0,4.0977755873D0,4.0167599494D0,3.8603972267D0,3.6286874194D0,3.3216305273D0, &
    2.9392265506D0 /)
real*8,parameter :: avgcn_init(103)=(/ &
    0.3921100000D0,0.0810600000D0,0.9910100000D0,0.7499500000D0,1.1543700000D0,1.6691400000D0, &
    1.4250300000D0,0.8718100000D0,0.6334000000D0,0.0876700000D0,0.8740600000D0,0.8754800000D0, &
    1.2147200000D0,1.1335000000D0,1.6890600000D0,1.0221600000D0,0.5386400000D0,0.0827800000D0, &
    1.4096300000D0,1.1954700000D0,1.5142100000D0,1.7892000000D0,2.0646100000D0,1.6905600000D0, &
    1.6563700000D0,1.5128400000D0,1.3179000000D0,0.9749800000D0,0.5334600000D0,0.6585000000D0, &
    0.9696500000D0,1.0083100000D0,1.0871000000D0,0.8222200000D0,0.5449300000D0,0.1647100000D0, &
    1.2490800000D0,1.2198700000D0,1.5657400000D0,1.8697600000D0,1.8947900000D0,1.7085000000D0, &
    1.5521300000D0,1.4903300000D0,1.3177400000D0,0.6991700000D0,0.5528200000D0,0.6642200000D0, &
    0.9069800000D0,1.0976200000D0,1.2183000000D0,0.7321900000D0,0.5498700000D0,0.2467100000D0, &
    1.5680600000D0,1.1677300000D0,1.6642500000D0,1.6032600000D0,1.6032600000D0,1.6032600000D0, &
    1.6032600000D0,1.6032600000D0,1.6032600000D0,1.6032600000D0,1.6032600000D0,1.6032600000D0, &
    1.6032600000D0,1.6032600000D0,1.6032600000D0,1.6032600000D0,1.6032600000D0,1.8191000000D0, &
    1.8175100000D0,1.6802300000D0,1.5224100000D0,1.4602600000D0,1.1110400000D0,0.9102600000D0, &
    0.5218000000D0,1.4895900000D0,0.8441800000D0,0.9426900000D0,1.5171900000D0,0.7287100000D0, &
    0.5137000000D0,0.2678200000D0,1.2122500000D0,1.5797100000D0,1.7549800000D0,1.7549800000D0, &
    1.7549800000D0,1.7549800000D0,1.7549800000D0,1.7549800000D0,1.7549800000D0,1.7549800000D0, &
    1.7549800000D0,1.7549800000D0,1.7549800000D0,1.7549800000D0,1.7549800000D0,1.7549800000D0, &
    1.7549800000D0 /)
real*8,parameter :: en_init(103)=(/ &
    2.20D0,3.00D0,0.98D0,1.57D0,2.04D0,2.55D0,3.04D0,3.44D0,3.98D0,4.50D0,0.93D0,1.31D0, &
    1.61D0,1.90D0,2.19D0,2.58D0,3.16D0,3.50D0,0.82D0,1.00D0,1.36D0,1.54D0,1.63D0,1.66D0, &
    1.55D0,1.83D0,1.88D0,1.91D0,1.90D0,1.65D0,1.81D0,2.01D0,2.18D0,2.55D0,2.96D0,3.00D0, &
    0.82D0,0.95D0,1.22D0,1.33D0,1.60D0,2.16D0,1.90D0,2.20D0,2.28D0,2.20D0,1.93D0,1.69D0, &
    1.78D0,1.96D0,2.05D0,2.10D0,2.66D0,2.60D0,0.79D0,0.89D0,1.10D0,1.12D0,1.13D0,1.14D0, &
    1.15D0,1.17D0,1.18D0,1.20D0,1.21D0,1.22D0,1.23D0,1.24D0,1.25D0,1.26D0,1.27D0,1.30D0, &
    1.50D0,2.36D0,1.90D0,2.20D0,2.20D0,2.28D0,2.54D0,2.00D0,1.62D0,2.33D0,2.02D0,2.00D0, &
    2.20D0,2.20D0,0.80D0,0.90D0,1.00D0,1.10D0,1.10D0,1.10D0,1.20D0,1.20D0,1.10D0,1.30D0, &
    1.20D0,1.30D0,1.30D0,1.30D0,1.30D0,1.30D0,1.20D0 /)

chiparm=0D0; etaparm=0D0; radparm=0D0
kcnchiparm=0D0; kqchiparm=0D0; kqetaparm=0D0
capparm=0D0; rcovparm=0D0; avgcnparm=1D0; enparm=0D0

chiparm(1:103)=chi_init(1:103)
etaparm(1:103)=eta_init(1:103)
radparm(1:103)=rad_init(1:103)
kcnchiparm(1:103)=kcnchi_init(1:103)
kqchiparm(1:103)=kqchi_init(1:103)
kqetaparm(1:103)=kqeta_init(1:103)
capparm(1:103)=cap_init(1:103)
rcovparm(1:103)=rcov_init(1:103)
avgcnparm(1:103)=avgcn_init(1:103)
enparm(1:103)=en_init(1:103)/3.98D0
end subroutine


!!---- Pairwise DFT-D3 van der Waals radius (in Angstrom, matching multicharge rvdw = get_vdw_rad*autoaa)
!! Compact exact integer*1e4 encoding of all 5356 lower-triangular pairs for Z = 1..103 from mctc-lib vdwrad.f90.
real*8 function eeqbc_rvdw(iZ,jZ)
implicit none
integer,intent(in) :: iZ,jZ
integer ilo,ihi,idx

integer,parameter :: ivdw1(2700)=(/ &
    21823,18547,17347,29086,25732,34956,23550,25095,29802,30982,25141,23917,29977,29484,32160,24492,22527,31933, &
    30214,29531,29103,23667,21328,28784,27660,27776,27063,26225,21768,20625,26395,26648,26482,25697,24846,24817, &
    20646,19891,25086,26908,26233,24770,23885,23511,22996,19892,19251,24190,25473,24994,24091,23176,22571,21946, &
    21374,29898,26397,36031,31219,37620,32485,29357,27093,25781,24839,37082,25129,27321,31052,32962,31331,32000, &
    29586,30822,28582,27120,32570,34839,28766,27427,32776,32363,35929,32826,30911,29369,29030,27789,33921,33970, &
    40106,28884,26605,37513,31613,33605,33325,30991,29297,28674,27571,38129,33266,37105,37917,28304,25538,33932, &
    31193,31866,31245,30465,28727,27664,26926,34608,32984,35142,35418,35017,26190,24797,31331,30540,30651,29879, &
    29054,28805,27330,26331,32096,35668,33684,33686,33180,33107,24757,24019,29789,31468,29768,28848,27952,27457, &
    26881,25728,30574,33264,33562,32529,31916,31523,31046,23725,23289,28760,29804,29093,28040,27071,26386,25720, &
    25139,29517,31606,32085,31692,30982,30352,29730,29148,32147,28315,38724,34621,38823,33760,30746,28817,27552, &
    26605,39740,36192,36569,39586,36188,33917,32479,31434,42411,27597,30588,33474,36214,34353,34729,32487,33200, &
    30914,29403,34972,37993,36773,38678,35808,38243,35826,34156,38765,41035,27361,29765,32475,35004,34185,34378, &
    32084,32787,30604,29187,34037,36759,36586,38327,35372,37665,35310,33700,37788,39804,38903,26832,29060,32613, &
    34359,33538,33860,31550,32300,30133,28736,34024,36142,35979,35295,34834,37140,34782,33170,37434,39623,38181, &
    37642,26379,28494,31840,34225,32771,33401,31072,31885,29714,28319,33315,35979,35256,34980,34376,36714,34346, &
    32723,36859,38985,37918,37372,37211,29230,26223,34161,28999,30557,33308,30555,28508,27385,26640,35263,30277, &
    32990,37721,35017,32751,31368,30435,37873,32858,32140,31727,32178,34414,25490,27623,30991,33252,31836,32428, &
    30259,31225,29032,27621,32490,35110,34429,33845,33574,36045,33658,32013,36110,38241,37090,36496,36333,30896, &
    35462,24926,27136,30693,32699,31272,31893,29658,30972,28778,27358,32206,34566,33896,33257,32946,35693,33312, &
    31670,35805,37711,36536,35927,35775,30411,34885,34421,24667,26709,30575,32357,30908,31537,29235,30669,28476, &
    27054,32064,34519,33593,32921,32577,32161,32982,31339,35606,37582,36432,35833,35691,30161,34812,34339,34327, &
    24515,26338,30511,32229,30630,31265,28909,30253,28184,26764,31968,34114,33492,32691,32320,31786,32680,31036, &
    35453,37259,36090,35473,35327,30018,34413,33907,33593,33462,24413,26006,30540,31987,30490,31058,28643,29948, &
    27908,26491,31950,33922,33316,32585,32136,31516,32364,30752,35368,37117,35941,35313,35164,29962,34225,33699, &
    33370,33234,33008,24318,25729,30416,31639,30196,30843,28413,27436,27608,26271,31811,33591,33045,32349,31942, &
    31291,32111,30534,35189,36809,35635,35001,34854,29857,33897,33363,33027,32890,32655,32309,28502,26934,32467, &
    31921,35663,32541,30571,29048,28657,27438,33547,33510,39837,36871,34862,33389,32413,31708,36096,36280,36860, &
    35568,34836,32868,33994,33476,33170,32950,32874,32606,39579,29226,26838,37867,31732,33872,33643,31267,29541, &
    28505,27781,38475,33336,37359,38266,35733,33959,32775,31915,39878,38816,35810,35364,35060,38097,33925,33348, &
    33019,32796,32662,32464,37136,38619,29140,26271,34771,31774,32560,31970,31207,29406,28322,27571,35455,33514, &
    35837,36177,35816,33902,32604,31652,37037,36283,35858,35330,34884,35789,34094,33473,33118,32876,32707,32521, &
    35570,36496,36625,27300,25870,32471,31487,31667,30914,30107,29812,28300,27284,33259,33182,34707,34748,34279, &
    34182,32547,31353,35116,39432,38828,38303,37880,33760,37218,33408,33059,32698,32446,32229,34422,35023,35009, &
    35268,26026,25355,31129,32863,31029,30108,29227,28694,28109,26929,31958,34670,34018,33805,33218,32815,32346, &
    30994,33937,37266,36697,36164,35730,32522,35051,34686,34355,34084,33748,33496,33692,34052,33910,33849,33662, &
    25087,24814,30239,31312,30535,29457,28496,27780,27828,26532,31063,33143,33549,33120,32421,31787,31176,30613, &
    33082,35755,35222,34678,34231,31684,33528,33162,32827,32527,32308,32029,33173,33343,33092,32795,32452,32096, &
    32893,28991,40388,36100,39388,34475,31590,29812,28586,27683,41428,37911,38225,40372,37059,34935,33529,32492, &
    44352,40826,39733,39254,38646,39315,37837,37465,37211,37012,36893,36676,37736,40660,37926,36158,35017,34166, &
    46176,28786,31658,35823,37689,35762,35789,33552,34004,31722,30212,37241,39604,38500,39844,37035,39161,36751, &
    35075,41151,42877,41579,41247,40617,34874,39848,39280,39079,38751,38604,38277,38002,39981,37544,40371,38225, &
    36718,43092,44764,28997,30953,34524,36107,36062,35783,33463,33855,31746,30381,36019,37938,38697,39781,36877, &
    38736,36451,34890,39858,41179,40430,39563,39182,34002,38310,37716,37543,37203,37053,36742,38318,37631,37392, &
    39892,37832,36406,41701,43016,42196,28535,30167,33978,35363,35393,35301,32960,33352,31287,29967,36659,37239, &
    38070,37165,36368,38162,35885,34336,39829,40529,39584,39025,38607,33673,37658,37035,36866,36504,36339,36024, &
    37708,37283,36896,39315,37250,35819,41457,42280,41130,40597,30905,27998,36448,30739,32996,35262,32559,30518, &
    29394,28658,37514,32295,35643,37808,36931,34723,33357,32429,40280,35589,34636,34994,34309,36177,32946,32376, &
    32050,31847,31715,31599,35555,38111,37693,35718,34498,33662,41608,37417,36536,36154,38596,30301,27312,35821, &
    30473,32137,34679,31975,29969,28847,28110,36931,32076,34943,35956,36379,34190,32808,31860,39850,35105,34330, &
    33797,34155,36033,32737,32145,31807,31596,31461,31337,34812,36251,37152,35201,33966,33107,41128,36899,36082, &
    35604,37834,37543,29189,26777,34925,29648,31216,32940,30975,29757,28493,27638,36085,31214,34006,34793,35147, &
    33806,32356,31335,39144,34183,33369,32803,32679,34871,31714,31521,31101,30843,30670,30539,33890,35086,35895, &
    34783,33484,32559,40422,35967,35113,34576,36594,36313,35690,28578,26334,34673,29245,30732,32435,30338,29462, &
    28143,27240,35832,30789,33617,34246,34505,33443,31964,30913,38921,33713,32873,32281,32165,34386,31164,31220, &
    30761,30480,30295,30155,33495,34543,35260,34413,33085,32134,40170,35464,34587,34006,36027,35730,34945,34623, &
    28240,25960,34635,29032,30431,32115,29892,29148,27801,26873,35776,30568,33433,33949,34132,33116,31616,30548, &
    38859,33719,32917,32345,32274,34171,31293,30567,30565,30274,30087,29939,33293,34249,34902,34091,32744,31776, &
    40078,35374,34537,33956,35747,35430,34522,34160,33975,28004,25621,34617,29154,30203,31875,29548,28038,27472, &
    26530,35736,30584,33304,33748,33871,32028,31296,30214,38796,33337,32492,31883,31802,34050,30756,30478,30322, &
    30323,30163,30019,33145,34050,34656,33021,32433,31453,39991,35017,34141,33520,35583,35251,34243,33851,33662, &
    33525,27846,25324,34652,28759,30051,31692,29273,27615,27164,26212,35744,30275,33249,33627,33686,31669,30584, &
    29915,38773,33099,32231,31600,31520,34023,30426,30099,29920,29809,29800,29646,33068,33930,34486,32682,31729, &
    31168,39952,34796,33901,33255,35530,35183,34097,33683,33492,33360,33308,25424,26601,32555,32807,31384,31737, &
    29397,28429,28492,27225,33875,34910,34520,33608,33036,32345,32999,31487,37409,38392,37148,36439,36182,31753, &
    35210,34639,34265,34075,33828,33474,34071,33754,33646,33308,34393,32993,38768,39891,38310,37483,33417,33019, &
    32250,31832,31578,31564,31224,34620,29743,28058,34830,33474,36863,33617,31608,30069,29640,28427,35885,35219, &
    41314,38120,36015,34502,33498,32777,38635,38232,38486,37215,36487,34724,35627,35087,34757,34517,34423,34139, &
    41028,38388,36745,35562,34806,34272,40182,39991,40007,39282,37238,36498,35605,35211,35009,34859,34785,35621, &
    42623,30775,28275,40181,33385,35379,35036,32589,30804,30094,29003,40869,35088,39105,39833,37176,35323,34102, &
    33227,42702,40888,37560,37687,36681,36405,35569,34990,34659,34433,34330,34092,38867,40190,37961,36412,35405, &
    34681,43538,42136,39381,38912,39681,37909,36774,36262,35999,35823,35727,35419,40245,41874,30893,27917,37262, &
    33518,34241,35433,32773,30890,29775,29010,38048,35362,37746,37911,37511,35495,34149,33177,40129,38370,37739, &
    37125,37152,37701,35813,35187,34835,34595,34439,34242,37476,38239,38346,36627,35479,34639,41026,39733,39292, &
    38667,39513,38959,37698,37089,36765,36548,36409,35398,38759,39804,40150,29091,27638,35066,33377,33481,32633, &
    31810,31428,29872,28837,35929,35183,36729,36596,36082,35927,34224,32997,38190,41865,41114,40540,36325,35697, &
    35561,35259,34901,34552,34315,34091,36438,36879,36832,37043,35557,34466,39203,42919,42196,41542,37573,37039, &
    36546,36151,35293,34849,34552,35192,37673,38359,38525,38901,27806,27209,33812,34958,32913,31888,30990,30394, &
    29789,28582,34716,36883,36105,35704,35059,34619,34138,32742,37080,39773,39010,38409,37944,34465,37235,36808, &
    36453,36168,35844,35576,35772,35959,35768,35678,35486,34228,38107,40866,40169,39476,36358,35800,35260,34838, &
    34501,34204,33553,36487,36973,37398,37405,37459,37380,26848,26740,32925,33386,32473,31284,30301,29531,29602, &
    28272,33830,35358,35672,35049,34284,33621,33001,32451,36209,38299,37543,36920,36436,33598,35701,35266,34904, &
    34590,34364,34077,35287,35280,34969,34650,34304,33963,37229,39402,38753,38035,35499,34913,34319,33873,33520, &
    33209,32948,35052,36465,36696,36577,36388,36142,35889,33968,30122,42241,37887,40049,35384,32698,31083,29917, &
    29057,43340,39900,46588,41278,38125,36189,34851,33859,46531,43134,42258,41309,40692,40944,39850,39416,39112, &
    38873,38736,38473,46027,41538,38994,37419,36356,35548,48353,45413,43891,43416,43243,42753,42053,41790,41685, &
    41585,41536,40579,41980,44564,42192,40528,39489,38642,50567,30630,33271,40432,40046,41555,37426,35130,35174, &
    32884,31378,41894,42321,41725,41833,38929,40544,38118,36414,46373,46268,44750,44134,43458,38582,42583,41898, &
    41562,41191,41069,40639,41257,41974,39532,41794,39660,38130,48160,48272,46294,45840,40770,40088,39103,38536, &
    38324,37995,37826,42294,43380,44352,41933,44580,42554,41072,50454,51814,30632,32662,36432,38088,37910,37381, &
    35093,35155,33047,31681,37871,39924,40637,41382,38591,40164,37878,36316,41741,43166,42395,41831,41107,35857, &
    40270,39676,39463,39150,39021,38708,40240,41551,39108,41337,39289,37873,43666,45080,44232,43155,38461,38007, &
    36991,36447,36308,35959,35749,40359,43124,43539,41122,43772,41785,40386,47004,48604,46261,29455,32470,36108, &
    38522,36625,36598,34411,34660,32415,30944,37514,40397,39231,40561,37860,39845,37454,35802,41366,43581,42351, &
    42011,41402,35381,40653,40093,39883,39570,39429,39112,38728,40682,38351,41054,38928,37445,43415,45497,43833, &
    43122,38051,37583,36622,36108,35971,35628,35408,40780,40727,42836,40553,43647,41622,40178,45802,49125,45861, &
    46201,29244,32241,35848,38293,36395,36400,34204,34499,32253,30779,37257,40170,39003,40372,37653,39672,37283, &
    35630,41092,43347,42117,41793,41179,35139,40426,39867,39661,39345,39200,38883,38498,40496,38145,40881,38756, &
    37271,43128,45242,43578,42870,37796,37318,36364,35854,35726,35378,35155,40527,40478,42630,40322,43449,41421, &
    39975,45499,48825,45601,45950,45702,29046,32044,35621,38078,36185,36220,34019,34359,32110,30635,37037,39958, &
    38792,40194,37460,39517,37128,35474,40872,43138,41906,41593,40973,34919,40216,39657,39454,39134,38986,38669, &
    38289,40323,37954,40725,38598,37113,42896,45021,43325,42645,37571,37083,36136,35628,35507,35155,34929,40297, &
    40234,42442,40112,43274,41240,39793,45257,48568,45353,45733,45485,45271,28878,31890,35412,37908,35974,36078, &
    33871,34243,31992,30513,36831,39784,38579,40049,37304,39392,37002,35347,40657,42955,41705,41424,40800,34717, &
    40043,39485,39286,38965,38815,38500,38073,40180,37796,40598,38470,36983,42678,44830,43132,42444,37370,36876, &
    35935,35428,35314,34958,34730,40117,40043,42287,39939,43134,41096,39646,45032,48356,45156,45544,45297,45083, &
    44896,28709,31737,35199,37734,35802,35934,33724,34128,31877,30396,36624,39608,38397,39893,37145,39266,36877, &
    35222,40448,42771,41523,41247,40626,34530,39866,39310,39115,38792,38641,38326,37892,40025,37636,40471,38343, &
    36854,42464,44635,42939,42252,37169,36675,35739,35235,35126,34768,34537,39932,39854,42123,39765,42992,40951, &
    39500,44811,48135,44959,45351,45105,44891,44705,44515,28568,31608,35050,37598,35665,35803,33601,34031,31779, &
    30296,36479,39471,38262,39773,37015,39162,36771,35115,40306,42634,41385,41116,40489,34366,39732,39176,38983, &
    38659,38507,38191,37757,39907,37506,40365,38235,36745,42314,44490,42792,42105,37003,36510,35578,35075,34971, &
    34609,34377,39788,39712,41997,39624,42877,40831,39378,44655,47974,44813,45209,44964,44750,44565,44375,44234, &
    26798,30151,32586,35292,35391,34902,32887,33322,31228,29888,34012,37145,37830,36665,35898,38077,35810,34265, &
    37726,40307,39763,38890,38489,32706,37595,36984,36772,36428,36243,35951,37497,36775,36364,39203,37157,35746, &
    39494,42076,41563,40508,35329,34780,33731,33126,32846,32426,32135,37491,39006,38332,38029,41436,39407,37998, &
    41663,45309,43481,42911,42671,42415,42230,42047,41908,41243,25189,29703,33063,36235,34517,33989,32107,32434, &
    30094,28580,34253,38157,37258,36132,35297,37566,35095,33368,37890,41298,40190,39573,39237,32677,38480,38157, &
    37656,37317,37126,36814,36793,36218,35788,38763,36572,35022,39737,43255,41828,41158,35078,34595,33600,33088, &
    32575,32164,31856,38522,38665,38075,37772,41391,39296,37772,42134,47308,43787,43894,43649,43441,43257,43073, &
    42941,41252,42427,30481,29584,36919,35990,38881,34209,31606,31938,29975,28646,38138,37935,37081,39155,35910, &
    34808,34886,33397,41336,41122,39888,39543,38917,35894,38131,37635,37419,37071,36880,36574,36546,39375,36579, &
    35870,36361,35039,43149,42978,41321,41298,38164,37680,37154,36858,36709,36666,36517,38174,38608,41805,39102, &
    38394,38968,37673,45274,46682,43344,43639,43384,43162,42972,42779,42636,40253,41168,41541,28136,30951,34635, &
    36875,34987,35183,32937,33580,31325,29832,36078,38757,37616,39222,36370,38647,36256,34595,39874,41938,40679, &
    40430,39781,33886,39008,38463,38288,37950,37790,37472,37117,39371,36873,39846,37709,36210,41812,43750,42044, &
    41340,36459,35929,35036,34577,34528,34146,33904,39014,39031,41443,38961,42295,40227,38763,44086,47097,44064, &
    44488,44243,44029,43842,43655,43514,41162,42205,41953,42794,28032,30805,34519,36700,34827,35050,32799,33482, &
    31233,29747,35971,38586,37461,39100,36228,38535,36147,34490,39764,41773,40511,40270,39614,33754,38836,38291, &
    38121,37780,37619,37300,36965,39253,36734,39733,37597,36099,41683,43572,41862,41153,36312,35772,34881,34429, &
    34395,34009,33766,38827,38868,41316,38807,42164,40092,38627,43936,46871,43882,44316,44073,43858,43672,43485, &
    43344,40984,42036,41791,42622,42450,27967,30689,34445,36581,34717,34951,32694,33397,31147,29661,35898,38468, &
    37358,39014,36129,38443,36054,34396,39683,41656,40394,40158,39498,33677,38718,38164,38005,37662,37500,37181, &
    36863,39170,36637,39641,37503,36004,41590,43448,41739,41029,36224,35677,34785,34314,34313,33923,33680,38698, &
    38758,41229,38704,42063,39987,38519,43832,46728,43759,44195,43952,43737,43551,43364,43223,40861,41911,41676, &
    42501,42329,42208,27897,30636,34344,36480,34626,34892,32626,33344,31088,29597,35804,38359,37251,38940,36047, &
    38375,35990,34329,39597,41542,40278,40048,39390,33571,38608,38056,37899,37560,37400,37081,36758,39095,36552, &
    39572,37436,35933,41508,43337,41624,40916,36126,35582,34684,34212,34207,33829,33586,38604,38658,41156,38620, &
    41994,39917,38446,43750,46617,43644,44083,43840,43625,43439,43253,43112,40745,41807,41578,42390,42218,42097, &
    41986,28395,30081,33171,34878,35360,35145,32809,33307,31260,29940,34741,36675,37832,36787,36156,38041,35813, &
    34301,38480,39849,39314,38405,38029,32962,37104,36515,36378,36020,35849,35550,37494,36893,36666,39170,37150, &
    35760,40268,41596,41107,39995,35574,35103,34163,33655,33677,33243,32975,37071,39047,38514,38422,38022,39323, &
    37932,42343,44583,43115,42457,42213,41945,41756,41569,41424,40620,40494,39953,40694,40516,40396,40280,40130, &
    29007,29674,38174,35856,36486,35339,32832,33154,31144,29866,39618,38430,39980,38134,36652,37985,35756,34207, &
    44061,42817,41477,40616,39979,36492,38833,38027,37660,37183,36954,36525,39669,38371,37325,39160,37156,35714, &
    46036,44620,43092,42122,38478,37572,36597,35969,35575,35386,35153,37818,41335,40153,39177,38603,39365,37906, &
    47936,47410,45461,45662,45340,45059,44832,44604,44429,42346,44204,43119,43450,43193,43035,42933,41582,42450, &
    28559,29050,38325,35442,35077,34905,32396,32720,30726,29467,39644,38050,38981,37762,36216,37531,35297,33742, &
    43814,42818,41026,40294,39640,36208,38464,37648,37281,36790,36542,36117,38650,38010,36894,38713,36699,35244, &
    45151,44517,42538,41483,38641,37244,36243,35589,35172,34973,34715,37340,40316,39958,38687,38115,38862,37379, &
    47091,47156,45199,45542,45230,44959,44750,44529,44361,41774,43774,42963,43406,43159,43006,42910,41008,41568 /)
integer,parameter :: ivdw2(2656)=(/ &
    40980,28110,28520,37480,35105,34346,33461,31971,32326,30329,29070,38823,37928,38264,37006,35797,37141,34894, &
    33326,43048,42217,40786,39900,39357,36331,38333,37317,36957,36460,36197,35779,37909,37257,36476,35729,36304, &
    34834,44368,43921,42207,41133,38067,37421,36140,35491,35077,34887,34623,36956,39568,38976,38240,37684,38451, &
    36949,46318,46559,44533,44956,44641,44366,44155,43936,43764,41302,43398,42283,42796,42547,42391,42296,40699, &
    41083,40319,39855,27676,28078,36725,34804,33775,32411,31581,31983,29973,28705,38070,37392,37668,36263,35402, &
    36807,34545,32962,42283,41698,40240,39341,38711,35489,37798,37000,36654,36154,35882,35472,37289,36510,36078, &
    35355,35963,34480,43587,43390,41635,40536,37193,36529,35512,34837,34400,34191,33891,36622,38934,38235,37823, &
    37292,38106,36589,45535,46013,43961,44423,44109,43835,43625,43407,43237,40863,42835,41675,42272,42025,41869, &
    41774,40126,40460,39815,39340,38955,26912,27604,36037,34194,33094,31710,30862,31789,29738,28427,37378,36742, &
    36928,35512,34614,34087,34201,32607,41527,40977,39523,38628,38002,34759,37102,36466,36106,35580,35282,34878, &
    36547,35763,35289,35086,35593,34099,42788,42624,40873,39770,36407,35743,35178,34753,33931,33694,33339,36002, &
    38164,37478,37028,36952,37669,36137,44698,45488,43168,43646,43338,43067,42860,42645,42478,40067,42349,40958, &
    41543,41302,41141,41048,39410,39595,38941,38465,38089,37490,27895,25849,36484,30162,31267,32125,30043,29572, &
    28197,27261,37701,32446,35239,34696,34261,33508,31968,30848,41496,36598,35111,34199,33809,35382,32572,32100, &
    31917,31519,31198,31005,35071,35086,35073,34509,33120,32082,42611,38117,36988,35646,36925,36295,35383,34910, &
    34625,34233,34007,32329,36723,36845,36876,36197,34799,33737,44341,40525,39011,38945,38635,38368,38153,37936, &
    37758,34944,34873,39040,37110,36922,36799,36724,35622,36081,35426,34922,34498,33984,34456,27522,25524,35742, &
    29508,30751,30158,29644,28338,27891,26933,36926,31814,34528,34186,33836,32213,31626,30507,40548,35312,34244, &
    33409,32810,34782,31905,31494,31221,31128,30853,30384,34366,34562,34638,33211,32762,31730,41632,36825,35822, &
    34870,36325,35740,34733,34247,33969,33764,33525,31984,35989,36299,36433,34937,34417,33365,43304,39242,37793, &
    37623,37327,37071,36860,36650,36476,33849,33534,38216,35870,35695,35584,35508,34856,35523,34934,34464,34055, &
    33551,33888,33525,27202,25183,34947,28731,30198,31457,29276,27826,27574,26606,36090,30581,33747,33677,33450, &
    31651,31259,30147,39498,33857,32917,32154,31604,34174,30735,30342,30096,30136,29855,29680,33604,34037,34243, &
    32633,31810,31351,40557,35368,34526,33699,35707,35184,34085,33595,33333,33143,33041,31094,35193,35745,36025, &
    34338,33448,32952,42158,37802,36431,36129,35853,35610,35406,35204,35036,32679,32162,37068,34483,34323,34221, &
    34138,33652,34576,34053,33618,33224,32711,33326,32950,32564,25315,26104,32734,32299,31090,29942,29159,28324, &
    28350,27216,33994,34475,34354,33438,32807,32169,32677,31296,37493,38075,36846,36104,35577,32052,34803,34236, &
    33845,33640,33365,33010,33938,33624,33440,33132,34035,32754,38701,39523,38018,37149,33673,33199,32483,32069, &
    31793,31558,31395,34097,35410,35228,35116,34921,34781,34690,40420,41759,40078,40450,40189,39952,39770,39583, &
    39434,37217,38228,37826,38640,38446,38314,38225,36817,37068,36555,36159,35831,35257,32133,31689,31196,33599, &
    29852,27881,35284,33493,36958,33642,31568,30055,29558,28393,36287,35283,41511,38259,36066,34527,33480,32713, &
    39037,38361,38579,37311,36575,35176,35693,35157,34814,34559,34445,34160,41231,38543,36816,35602,34798,34208, &
    40542,40139,40165,39412,37698,36915,36043,35639,35416,35247,35153,35654,42862,40437,38871,37741,36985,36413, &
    42345,43663,43257,40869,40612,40364,40170,39978,39834,39137,38825,38758,39143,38976,38864,38768,39190,41613, &
    40566,39784,39116,38326,37122,36378,35576,35457,43127,31160,28482,40739,33599,35698,35366,32854,31039,29953, &
    29192,41432,35320,39478,40231,37509,35604,34340,33426,43328,38288,37822,37909,36907,36864,35793,35221,34883, &
    34649,34514,34301,39256,40596,38307,36702,35651,34884,44182,42516,39687,39186,39485,38370,37255,36744,36476, &
    36295,36193,35659,40663,42309,40183,38680,37672,36923,45240,44834,41570,43204,42993,42804,42647,42481,42354, &
    38626,38448,42267,41799,41670,38738,38643,38796,40575,40354,39365,38611,37847,37388,36826,36251,35492,40889, &
    42764,31416,28325,37735,33787,34632,35923,33214,31285,30147,29366,38527,35602,38131,38349,37995,35919,34539, &
    33540,40654,38603,37972,37358,37392,38157,36055,35438,35089,34853,34698,34508,37882,38682,38837,37055,35870, &
    35000,41573,40005,39568,38936,39990,39433,38172,37566,37246,37033,36900,35697,39183,40262,40659,38969,37809, &
    36949,42765,42312,41401,40815,40580,40369,40194,40017,39874,38312,38120,39454,39210,39055,38951,38866,38689, &
    39603,39109,39122,38233,37438,37436,36981,36555,35452,39327,40658,41175,29664,28209,35547,33796,33985,33164, &
    32364,31956,30370,29313,36425,35565,37209,37108,36639,36484,34745,33492,38755,42457,37758,37161,36693,36155, &
    35941,35643,35292,34950,34720,34503,36936,37392,37388,37602,36078,34960,39800,43518,42802,38580,38056,37527, &
    37019,36615,35768,35330,35038,35639,38192,38883,39092,39478,37995,36896,41165,45232,44357,44226,44031,43860, &
    43721,43580,43466,42036,42037,38867,42895,42766,42662,42598,38408,39169,38681,38250,37855,37501,36753,35499, &
    34872,35401,38288,39217,39538,40054,28388,27890,34329,35593,33488,32486,31615,31000,30394,29165,35267,37479, &
    36650,36263,35658,35224,34762,33342,37738,40333,39568,38975,38521,34929,37830,37409,37062,36786,36471,36208, &
    36337,36519,36363,36278,36110,34825,38795,41448,40736,40045,36843,36291,35741,35312,34974,34472,34034,37131, &
    37557,37966,38005,38068,38015,36747,40222,43207,42347,42191,41990,41811,41666,41521,41401,39970,39943,39592, &
    40800,40664,40559,40488,39882,40035,39539,39138,38798,38355,35359,34954,33962,35339,37595,38250,38408,38600, &
    38644,27412,27489,33374,33950,33076,31910,30961,30175,30280,28929,34328,35883,36227,35616,34894,34241,33641, &
    33120,36815,38789,38031,37413,36939,34010,36225,35797,35443,35139,34923,34642,35860,35849,35570,35257,34936, &
    34628,37874,39916,39249,38530,35932,35355,34757,34306,33953,33646,33390,35637,37053,37266,37177,36996,36775, &
    36558,39331,41655,40879,40681,40479,40299,40152,40006,39883,38500,38359,38249,39269,39133,39025,38948,38422, &
    38509,37990,37570,37219,36762,34260,33866,33425,35294,37022,37497,37542,37494,37370,37216,33286,35286,45857, &
    42143,39714,39428,38857,37714,37857,38286,48714,46571,44857,43571,44429,43286,42857,42428,53857,50714,47714, &
    46143,46000,44429,44000,43571,43000,42857,43143,44286,44714,44286,45143,44429,45000,45429,55714,52572,49714, &
    48572,47571,46428,45143,44857,44857,44143,45143,46286,47000,46714,46714,46286,47571,47429,58571,53857,51857, &
    49714,51286,51143,51000,50857,50286,50428,50286,50143,50000,50000,49857,50571,49571,48286,47429,46286,45572, &
    45286,44572,44714,44857,47571,47286,47286,48143,47429,48429,49000,57428,30429,32429,43000,39286,36857,36571, &
    36000,34857,35000,35428,45857,43714,42000,40714,41572,40429,40000,39571,51000,47857,44857,43286,43143,41572, &
    41143,40714,40143,40000,40286,41429,41857,41429,42285,41572,42143,42571,52857,49714,46857,45714,44714,43571, &
    42285,42000,42000,41286,42285,43429,44143,43857,43857,43429,44714,44572,55714,51000,49000,46857,48429,48286, &
    48143,48000,47429,47571,47429,47286,47143,47143,47000,47714,46714,45429,44572,43429,42714,42428,41715,41857, &
    42000,44714,44429,44429,45286,44572,45572,46143,54571,51714,28428,30429,41000,37286,34857,34572,34000,32857, &
    33000,33429,43857,41715,40000,38714,39571,38428,38000,37572,49000,45857,42857,41286,41143,39571,39143,38714, &
    38143,38000,38286,39428,39857,39428,40286,39571,40143,40571,50857,47714,44857,43714,42714,41572,40286,40000, &
    40000,39286,40286,41429,42143,41857,41857,41429,42714,42571,53714,49000,47000,44857,46428,46286,46143,46000, &
    45429,45572,45429,45286,45143,45143,45000,45714,44714,43429,42571,41429,40714,40429,39714,39857,40000,42714, &
    42428,42428,43286,42571,43571,44143,52572,49714,47714,27143,29143,39714,36000,33572,33286,32714,31571,31714, &
    32143,42571,40429,38714,37429,38286,37143,36714,36286,47714,44572,41572,40000,39857,38286,37857,37429,36857, &
    36714,37000,38143,38571,38143,39000,38286,38857,39286,49571,46428,43571,42428,41429,40286,39000,38714,38714, &
    38000,39000,40143,40857,40571,40571,40143,41429,41286,52429,47714,45714,43571,45143,45000,44857,44714,44143, &
    44286,44143,44000,43857,43857,43714,44429,43429,42143,41286,40143,39428,39143,38428,38571,38714,41429,41143, &
    41143,42000,41286,42285,42857,51286,48429,46428,45143,26286,28286,38857,35143,32714,32429,31857,30715,30857, &
    31285,41715,39571,37857,36571,37429,36286,35857,35428,46857,43714,40714,39143,39000,37429,37000,36571,36000, &
    35857,36143,37286,37714,37286,38143,37429,38000,38428,48714,45572,42714,41572,40571,39428,38143,37857,37857, &
    37143,38143,39286,40000,39714,39714,39286,40571,40429,51571,46857,44857,42714,44286,44143,44000,43857,43286, &
    43429,43286,43143,43000,43000,42857,43571,42571,41286,40429,39286,38571,38286,37572,37714,37857,40571,40286, &
    40286,41143,40429,41429,42000,50428,47571,45572,44286,43429,26429,28428,39000,35286,32857,32571,32000,30857, &
    31000,31428,41857,39714,38000,36714,37572,36429,36000,35571,47000,43857,40857,39286,39143,37572,37143,36714, &
    36143,36000,36286,37429,37857,37429,38286,37572,38143,38571,48857,45714,42857,41715,40714,39571,38286,38000, &
    38000,37286,38286,39428,40143,39857,39857,39428,40714,40571,51714,47000,45000,42857,44429,44286,44143,44000, &
    43429,43571,43429,43286,43143,43143,43000,43714,42714,41429,40571,39428,38714,38428,37714,37857,38000,40714, &
    40429,40429,41286,40571,41572,42143,50571,47714,45714,44429,43571,43714,26572,28571,39143,35428,33000,32714, &
    32143,31000,31143,31571,42000,39857,38143,36857,37714,36571,36143,35714,47143,44000,41000,39428,39286,37714, &
    37286,36857,36286,36143,36429,37572,38000,37572,38428,37714,38286,38714,49000,45857,43000,41857,40857,39714, &
    38428,38143,38143,37429,38428,39571,40286,40000,40000,39571,40857,40714,51857,47143,45143,43000,44572,44429, &
    44286,44143,43571,43714,43571,43429,43286,43286,43143,43857,42857,41572,40714,39571,38857,38571,37857,38000, &
    38143,40857,40571,40571,41429,40714,41715,42285,50714,47857,45857,44572,43714,43857,44000,26714,28714,39286, &
    35571,33143,32857,32286,31143,31285,31714,42143,40000,38286,37000,37857,36714,36286,35857,47286,44143,41143, &
    39571,39428,37857,37429,37000,36429,36286,36571,37714,38143,37714,38571,37857,38428,38857,49143,46000,43143, &
    42000,41000,39857,38571,38286,38286,37572,38571,39714,40429,40143,40143,39714,41000,40857,52000,47286,45286, &
    43143,44714,44572,44429,44286,43714,43857,43714,43571,43429,43429,43286,44000,43000,41715,40857,39714,39000, &
    38714,38000,38143,38286,41000,40714,40714,41572,40857,41857,42428,50857,48000,46000,44714,43857,44000,44143, &
    44286,25857,27857,38428,34714,32286,32000,31428,30286,30429,30857,41286,39143,37429,36143,37000,35857,35428, &
    35000,46428,43286,40286,38714,38571,37000,36571,36143,35571,35428,35714,36857,37286,36857,37714,37000,37572, &
    38000,48286,45143,42285,41143,40143,39000,37714,37429,37429,36714,37714,38857,39571,39286,39286,38857,40143, &
    40000,51143,46428,44429,42285,43857,43714,43571,43429,42857,43000,42857,42714,42571,42571,42428,43143,42143, &
    40857,40000,38857,38143,37857,37143,37286,37429,40143,39857,39857,40714,40000,41000,41572,50000,47143,45143, &
    43857,43000,43143,43286,43429,42571,25857,27857,38428,34714,32286,32000,31428,30286,30429,30857,41286,39143, &
    37429,36143,37000,35857,35428,35000,46428,43286,40286,38714,38571,37000,36571,36143,35571,35428,35714,36857, &
    37286,36857,37714,37000,37572,38000,48286,45143,42285,41143,40143,39000,37714,37429,37429,36714,37714,38857, &
    39571,39286,39286,38857,40143,40000,51143,46428,44429,42285,43857,43714,43571,43429,42857,43000,42857,42714, &
    42571,42571,42428,43143,42143,40857,40000,38857,38143,37857,37143,37286,37429,40143,39857,39857,40714,40000, &
    41000,41572,50000,47143,45143,43857,43000,43143,43286,43429,42571,42571,26143,28143,38714,35000,32571,32286, &
    31714,30572,30715,31143,41572,39428,37714,36429,37286,36143,35714,35286,46714,43571,40571,39000,38857,37286, &
    36857,36429,35857,35714,36000,37143,37572,37143,38000,37286,37857,38286,48572,45429,42571,41429,40429,39286, &
    38000,37714,37714,37000,38000,39143,39857,39571,39571,39143,40429,40286,51429,46714,44714,42571,44143,44000, &
    43857,43714,43143,43286,43143,43000,42857,42857,42714,43429,42428,41143,40286,39143,38428,38143,37429,37572, &
    37714,40429,40143,40143,41000,40286,41286,41857,50286,47429,45429,44143,43286,43429,43571,43714,42857,42857, &
    43143,26143,28143,38714,35000,32571,32286,31714,30572,30715,31143,41572,39428,37714,36429,37286,36143,35714, &
    35286,46714,43571,40571,39000,38857,37286,36857,36429,35857,35714,36000,37143,37572,37143,38000,37286,37857, &
    38286,48572,45429,42571,41429,40429,39286,38000,37714,37714,37000,38000,39143,39857,39571,39571,39143,40429, &
    40286,51429,46714,44714,42571,44143,44000,43857,43714,43143,43286,43143,43000,42857,42857,42714,43429,42428, &
    41143,40286,39143,38428,38143,37429,37572,37714,40429,40143,40143,41000,40286,41286,41857,50286,47429,45429, &
    44143,43286,43429,43571,43714,42857,42857,43143,43143,25714,27714,38286,34572,32143,31857,31285,30143,30286, &
    30715,41143,39000,37286,36000,36857,35714,35286,34857,46286,43143,40143,38571,38428,36857,36429,36000,35428, &
    35286,35571,36714,37143,36714,37572,36857,37429,37857,48143,45000,42143,41000,40000,38857,37572,37286,37286, &
    36571,37572,38714,39428,39143,39143,38714,40000,39857,51000,46286,44286,42143,43714,43571,43429,43286,42714, &
    42857,42714,42571,42428,42428,42285,43000,42000,40714,39857,38714,38000,37714,37000,37143,37286,40000,39714, &
    39714,40571,39857,40857,41429,49857,47000,45000,43714,42857,43000,43143,43286,42428,42428,42714,42714,42285, &
    26000,28000,38571,34857,32429,32143,31571,30429,30572,31000,41429,39286,37572,36286,37143,36000,35571,35143, &
    46571,43429,40429,38857,38714,37143,36714,36286,35714,35571,35857,37000,37429,37000,37857,37143,37714,38143, &
    48429,45286,42428,41286,40286,39143,37857,37572,37572,36857,37857,39000,39714,39428,39428,39000,40286,40143, &
    51286,46571,44572,42428,44000,43857,43714,43571,43000,43143,43000,42857,42714,42714,42571,43286,42285,41000, &
    40143,39000,38286,38000,37286,37429,37572,40286,40000,40000,40857,40143,41143,41715,50143,47286,45286,44000, &
    43143,43286,43429,43571,42714,42714,43000,43000,42571,42857,26857,28857,39428,35714,33286,33000,32429,31285, &
    31428,31857,42285,40143,38428,37143,38000,36857,36429,36000,47429,44286,41286,39714,39571,38000,37572,37143, &
    36571,36429,36714,37857,38286,37857,38714,38000,38571,39000,49285,46143,43286,42143,41143,40000,38714,38428, &
    38428,37714,38714,39857,40571,40286,40286,39857,41143,41000,52143,47429,45429,43286,44857,44714,44572,44429, &
    43857,44000,43857,43714,43571,43571,43429,44143,43143,41857,41000,39857,39143,38857,38143,38286,38428,41143, &
    40857,40857,41715,41000,42000,42571,51000,48143,46143,44857,44000,44143,44286,44429,43571,43571,43857,43857, &
    43429,43714,44572,27143,29143,39714,36000,33572,33286,32714,31571,31714,32143,42571,40429,38714,37429,38286, &
    37143,36714,36286,47714,44572,41572,40000,39857,38286,37857,37429,36857,36714,37000,38143,38571,38143,39000, &
    38286,38857,39286,49571,46428,43571,42428,41429,40286,39000,38714,38714,38000,39000,40143,40857,40571,40571, &
    40143,41429,41286,52429,47714,45714,43571,45143,45000,44857,44714,44143,44286,44143,44000,43857,43857,43714, &
    44429,43429,42143,41286,40143,39428,39143,38428,38571,38714,41429,41143,41143,42000,41286,42285,42857,51286, &
    48429,46428,45143,44286,44429,44572,44714,43857,43857,44143,44143,43714,44000,44857,45143,25286,27286,37857, &
    34143,31714,31428,30857,29714,29857,30286,40714,38571,36857,35571,36429,35286,34857,34429,45857,42714,39714, &
    38143,38000,36429,36000,35571,35000,34857,35143,36286,36714,36286,37143,36429,37000,37429,47714,44572,41715, &
    40571,39571,38428,37143,36857,36857,36143,37143,38286,39000,38714,38714,38286,39571,39428,50571,45857,43857, &
    41715,43286,43143,43000,42857,42285,42428,42285,42143,42000,42000,41857,42571,41572,40286,39428,38286,37572, &
    37286,36571,36714,36857,39571,39286,39286,40143,39428,40429,41000,49428,46571,44572,43286,42428,42571,42714, &
    42857,42000,42000,42285,42285,41857,42143,43000,43286,41429 /)

ilo=min(iZ,jZ)
ihi=max(iZ,jZ)
idx=ilo+ihi*(ihi-1)/2
if (idx<=2700) then
    eeqbc_rvdw=dble(ivdw1(idx))/10000D0
else
    eeqbc_rvdw=dble(ivdw2(idx-2700))/10000D0
end if
end function








!!------------------------------------------------------------------------------
!!--------- Calculate MMFF94 atomic charges (0D & 1D/2D/3D PBC) ----------------
!! Reference: T. A. Halgren, J. Comput. Chem., 17, 490-641 (1996)
!! Infers covalent connectivity, Kekule bond orders, formal charges, rings,
!! MMFF94 aromaticity, atom types, bond types, and partial charges from
!! atomic elements, 3D coordinates, overall net charge, and cell vectors (when
!! PBC is present; or cross-cell connectivity from .mol/.mol2 when cell info
!! is absent).
!!------------------------------------------------------------------------------
subroutine MMFF94
use defvar
use util
implicit none
integer :: eleidx(ncenter),mmff_type(ncenter),fchg_int(ncenter)
real*8 :: xyz_bohr(3,ncenter),qarr(ncenter),mmff_fchg(ncenter),dipvec(3),cellv(3,3)
integer :: maxbond,nbond,chgnet_int,q_nat,warn_mask,npbci_fb,n_xcell_conn,ierr
integer :: isel,iatm,iprtbnd,k,n_untyped,conn_dim
integer,allocatable :: b_i(:),b_j(:),b_shift(:,:),bo_kek(:)
logical,allocatable :: atm_arom(:),bnd_arom(:),b_long(:)
logical :: use_conn_in
integer*2 :: dummy_conn(1,1)
character(len=6) :: sym_tab(99),sym_cur
character(len=8) :: typ_str
character(len=2) :: bstr
real*8 :: tmpchg,dipnorm

write(*,*)
write(*,"(a)") " Citation of MMFF94 method: T. A. Halgren, J. Comput. Chem., 17, 490-641 (1996)"
write(*,"(a)") " Supported elements: Covalently bonded H, C, N, O, F, Si, P, S, Cl, Br, I, as well as &
&isolated monoatomic ions (Li+, Na+, K+, Mg2+, Ca2+, Fe2+, Fe3+, Cu+, Cu2+, Zn2+, F-, Cl-, Br-)."
write(*,"(a)") " Note: Connectivity, bond orders, formal charges, and aromaticity are perceived &
&from atomic elements, 3D coordinates, overall net charge, and cell vectors (if present)."

!Determine default net charge from loaded file information if available
if (loadcharge/=-99) then
    chgnet_int=loadcharge
else if (nelec>0D0) then
    tmpchg=sum(a(:)%charge)-nelec
    chgnet_int=nint(tmpchg)
else
    chgnet_int=0
end if

do iatm=1,ncenter
    eleidx(iatm)=a(iatm)%index
    xyz_bohr(1,iatm)=a(iatm)%x
    xyz_bohr(2,iatm)=a(iatm)%y
    xyz_bohr(3,iatm)=a(iatm)%z
end do
cellv(:,1)=cellv1(:)
cellv(:,2)=cellv2(:)
cellv(:,3)=cellv3(:)
dummy_conn=0_2

iprtbnd=0

MMFF94cyc: do while(.true.)
    write(*,*)
    call menutitle("Merck Molecular Force Field 94 (MMFF94) atomic charges",10,1)
    write(*,*) "-1 Return"
    write(*,*) " 0 Start MMFF94 charge calculation"
    write(*,"(a,i5)") "  1 Set net charge of system, current:",chgnet_int
    if (iprtbnd==0) then
        write(*,*) " 2 Toggle printing perceived bonds and formal charges, current: No"
    else
        write(*,*) " 2 Toggle printing perceived bonds and formal charges, current: Yes"
    end if
    read(*,*) isel

    if (isel==-1) then
        return
    else if (isel==1) then
        write(*,*) "Input integer net charge of the system, e.g. 0, -1, or 1"
        read(*,*) chgnet_int
    else if (isel==2) then
        iprtbnd=1-iprtbnd
    else if (isel==0) then
        if (ifPBC==3) then
            write(*,"(/,a)") " 3D periodic boundary condition is enabled (cell-crossing bonds are perceived)."
        else if (ifPBC==2) then
            write(*,"(/,a)") " 2D periodic boundary condition is enabled (cell-crossing bonds are perceived)."
        else if (ifPBC==1) then
            write(*,"(/,a)") " 1D periodic boundary condition is enabled (cell-crossing bonds are perceived)."
        end if

        maxbond=max(64,8*ncenter)
        allocate(b_i(maxbond),b_j(maxbond),b_shift(3,maxbond),bo_kek(maxbond))
        allocate(atm_arom(ncenter),bnd_arom(maxbond),b_long(maxbond))

        use_conn_in = (ifPBC==0 .and. allocated(connmat) .and. (ifiletype==11 .or. ifiletype==13))

        write(*,*) "Perceiving molecular topology and calculating MMFF94 charges..."
        if (use_conn_in) then
            conn_dim = ncenter
            call calcMMFF94_core(ncenter,eleidx,xyz_bohr,chgnet_int,.true., &
                 ifPBC,cellv,.true.,conn_dim,connmat,maxbond, &
                 nbond,b_i,b_j,b_shift,bo_kek,fchg_int,atm_arom,bnd_arom,b_long, &
                 mmff_type,mmff_fchg,qarr,sym_tab,warn_mask,q_nat,npbci_fb,n_xcell_conn,ierr)
        else
            conn_dim = 1
            call calcMMFF94_core(ncenter,eleidx,xyz_bohr,chgnet_int,.true., &
                 ifPBC,cellv,.false.,conn_dim,dummy_conn,maxbond, &
                 nbond,b_i,b_j,b_shift,bo_kek,fchg_int,atm_arom,bnd_arom,b_long, &
                 mmff_type,mmff_fchg,qarr,sym_tab,warn_mask,q_nat,npbci_fb,n_xcell_conn,ierr)
        end if

        if (ierr==2) then
            write(*,*) "Error: Overlapping atoms detected (interatomic distance < 0.25 Angstrom)!"
            deallocate(b_i,b_j,b_shift,bo_kek,atm_arom,bnd_arom,b_long)
            cycle MMFF94cyc
        else if (ierr==3) then
            write(*,*) "Error: Perceived number of bonds exceeded internal buffer!"
            deallocate(b_i,b_j,b_shift,bo_kek,atm_arom,bnd_arom,b_long)
            cycle MMFF94cyc
        end if

        if (ifPBC==0 .and. n_xcell_conn>0) then
            write(*,"(a,i0,a)") " Note: Periodic connectivity detected from input file bond table (", &
                  n_xcell_conn," cross-cell bond(s))."
        end if

        !Report any reliability / ambiguity warnings clearly
        call mmff94_print_warnings(ncenter,eleidx,mmff_type,qarr,chgnet_int,q_nat,warn_mask,npbci_fb,n_untyped)

        if (iprtbnd==1) then
            write(*,"(/,' Perceived covalent bonds (total:',i6,'):')") nbond
            do k=1,nbond
                if (bnd_arom(k)) then
                    bstr="ar"
                else if (bo_kek(k)==2) then
                    bstr="2 "
                else if (bo_kek(k)==3) then
                    bstr="3 "
                else
                    bstr="1 "
                end if
                if (any(b_shift(:,k)/=0)) then
                    write(*,"(i6,':',i6,'(',a2,') -',i6,'(',a2,')  order=',a2,'  [cell shift:',i3,',',i3,',',i3,']')") &
                          k,b_i(k),ind2name(eleidx(b_i(k))),b_j(k),ind2name(eleidx(b_j(k))),bstr, &
                          b_shift(1,k),b_shift(2,k),b_shift(3,k)
                else if (b_long(k)) then
                    write(*,"(i6,':',i6,'(',a2,') -',i6,'(',a2,')  order=',a2,'  [cross-cell from input]')") &
                          k,b_i(k),ind2name(eleidx(b_i(k))),b_j(k),ind2name(eleidx(b_j(k))),bstr
                else
                    write(*,"(i6,':',i6,'(',a2,') -',i6,'(',a2,')  order=',a2)") &
                          k,b_i(k),ind2name(eleidx(b_i(k))),b_j(k),ind2name(eleidx(b_j(k))),bstr
                end if
            end do
        end if

        if (n_untyped>0) then
            write(*,"(/,' Error:',i5,' atom(s) could not be assigned valid MMFF94 atom types!')") n_untyped
            do iatm=1,ncenter
                if (mmff_type(iatm)==0) then
                    write(*,"('   Untyped atom:',i6,'(',a2,')  formal charge=',i3)") &
                          iatm,ind2name(eleidx(iatm)),fchg_int(iatm)
                end if
            end do
            write(*,"(a)") " MMFF94 charges cannot be reliably computed for this system."
            deallocate(b_i,b_j,b_shift,bo_kek,atm_arom,bnd_arom,b_long)
            cycle MMFF94cyc
        end if

        write(*,*)
        write(*,"(a)") "    Atom     MMFF94 type   Formal chg   MMFF94 charge"
        do iatm=1,ncenter
            if (mmff_type(iatm)>=1.and.mmff_type(iatm)<=99) then
                sym_cur=sym_tab(mmff_type(iatm))
            else
                sym_cur="UNKN  "
            end if
            typ_str="(" // trim(adjustl(sym_cur)) // ")"
            write(*,"(i6,'(',a2,')',3x,i3,1x,a8,2x,f10.4,3x,f13.8)") &
                  iatm,ind2name(eleidx(iatm)),mmff_type(iatm),typ_str,mmff_fchg(iatm),qarr(iatm)
        end do
        write(*,"(/,' Sum of atomic charges:',f14.8)") sum(qarr(:))
        if (abs(sum(qarr(:))-dble(chgnet_int))>1D-3) then
            write(*,"(a,i0,a)") " WARNING: Sum of MMFF94 charges does not match specified net charge (",chgnet_int, &
            ")! Calculated MMFF94 charges may be unreliable due to perception ambiguity or missing hydrogens."
        end if
        if (ifPBC==0.and.n_xcell_conn==0.and.chgnet_int==0.and.abs(sum(qarr(:)))<1D-3) then
            dipvec(1)=sum(qarr(:)*xyz_bohr(1,:))
            dipvec(2)=sum(qarr(:)*xyz_bohr(2,:))
            dipvec(3)=sum(qarr(:)*xyz_bohr(3,:))
            dipnorm=sqrt(sum(dipvec(:)**2))*au2debye
            write(*,"(' Dipole moment (X/Y/Z):',3f10.4,' Debye   Total:',f10.4,' Debye')") &
                  dipvec(:)*au2debye,dipnorm
        end if
        if (allocated(frag1)) then
            write(*,"(' Fragment charge:',f14.8)") sum(qarr(frag1))
        end if
        call outatmchg(10,qarr(:))
        deallocate(b_i,b_j,b_shift,bo_kek,atm_arom,bnd_arom,b_long)
    end if
end do MMFF94cyc
end subroutine


!!---- Print human-readable MMFF94 perception/reliability warnings
subroutine mmff94_print_warnings(natm,eleidx,mmff_type,qarr,chgnet_int,q_nat,warn_mask,npbci_fb,n_untyped)
implicit none
integer,intent(in) :: natm,eleidx(natm),mmff_type(natm),chgnet_int,q_nat,warn_mask,npbci_fb
real*8,intent(in) :: qarr(natm)
integer,intent(out) :: n_untyped
integer :: i

n_untyped = 0
do i = 1, natm
    if (mmff_type(i) == 0) n_untyped = n_untyped + 1
end do

if (warn_mask == 0 .and. npbci_fb == 0 .and. n_untyped == 0) return
write(*,*)
if (btest(warn_mask, 0)) then
    write(*,"(a)") " WARNING: Non-organic or metal atom(s) detected. MMFF94 is primarily parameterized for &
    &organic molecules (H,C,N,O,F,Si,P,S,Cl,Br,I) and selected monoatomic ions."
end if
if (btest(warn_mask, 1)) then
    write(*,"(a)") " WARNING: Abnormal atomic coordination detected (possible missing hydrogens or distorted &
    &geometry). MMFF94 requires all hydrogens to be explicitly present."
end if
if (btest(warn_mask, 2)) then
    write(*,"(a,i0,a,i0,a)") " WARNING: Specified net charge (",chgnet_int, &
    ") differs from natural closed-shell valence (",q_nat, &
    "). Please verify net charge and protonation state; results may be unreliable."
end if
if (btest(warn_mask, 3)) then
    write(*,"(a,i0,a)") " WARNING: Could not find an exact closed-shell Lewis assignment matching net charge (", &
    chgnet_int,"). Possible radical, missing hydrogens, distorted geometry, or incorrect net charge. &
    &Fallback assignment was used; calculated MMFF94 charges may be unreliable!"
end if
if (btest(warn_mask, 4)) then
    write(*,"(a)") " WARNING: Competing near-equivalent bond-order / formal-charge assignments were detected. &
    &Calculated MMFF94 charges may be unreliable due to resonance/electronic ambiguity."
end if
if (npbci_fb > 0) then
    write(*,"(a,i0,a)") " Note: Empirical partial bond charge increments (MMFFPBCI) were used for ",npbci_fb, &
    " bond(s) absent from MMFFCHG."
end if
end subroutine


!!---- Pure external computational core for MMFF94 (also shared by outmol / outmol2).
!!     Supports 0D isolated molecules, 1D/2D/3D periodic cells (with automatic minimal
!!     supercell expansion for small covalently bonded cells), and periodic cross-cell
!!     connectivity from .mol/.mol2 input bond tables when cell vectors are absent.
!!     ierr = 0: full MMFF94 typing & charges succeeded
!!            1: topology perceived, but >=1 atom could not be MMFF94-typed (useful for .mol/.mol2)
!!            2: overlapping atoms (< 0.25 A)
!!            3: maxbond buffer overflow
subroutine calcMMFF94_core(natm,eleidx,xyz_bohr,chgnet_int,skip_metal_bonds, &
                           pbc_dim_in,cellv_bohr,use_conn_in,conn_dim,conn_in,maxbond, &
                           nbond,b_i,b_j,b_shift,bo_kek,fchg_int,atm_arom,bnd_arom,b_long, &
                           mmff_type,mmff_fchg,qarr,sym_tab,warn_mask,q_nat,npbci_fb, &
                           n_xcell_conn,ierr)
implicit none
integer,intent(in) :: natm,eleidx(natm),chgnet_int,pbc_dim_in,conn_dim,maxbond
real*8,intent(in) :: xyz_bohr(3,natm),cellv_bohr(3,3)
logical,intent(in) :: skip_metal_bonds,use_conn_in
integer*2,intent(in) :: conn_in(conn_dim,conn_dim)
integer,intent(out) :: nbond,b_i(maxbond),b_j(maxbond),b_shift(3,maxbond),bo_kek(maxbond)
integer,intent(out) :: fchg_int(natm),mmff_type(natm),warn_mask,q_nat,npbci_fb,n_xcell_conn,ierr
logical,intent(out) :: atm_arom(natm),bnd_arom(maxbond),b_long(maxbond)
real*8,intent(out) :: mmff_fchg(natm),qarr(natm)
character(len=6),intent(out) :: sym_tab(99)

real*8,parameter :: b2a_loc = 0.529177210903D0
integer :: prop_tab(8,99),pbc_dim
real*8 :: pbci_tab(99),fcadj_tab(99),bci_tab(0:1,99,99)
logical :: bci_has(0:1,99,99),pbc_ok
real*8 :: cellv_ang(3,3),ginv(3,3),cell_h(3)
real*8,allocatable :: xyz_ang(:,:),b_len(:)

! Minimal supercell variables (used only for small covalently bonded periodic unit cells)
logical :: axis_bonded(3),axis_self(3),axis_multi(3),has_self_or_multi
integer :: rep(3),rep_min(3),p,k,k2,n_cells,n_sup,nb_sup,c1,c2,c3,t1,t2,t3,w1,w2,w3
integer :: s1,s2,s3,idx_u,idx_v,e_sup,i,cell_id,chg_sup,q_nat_sup,npbci_sup,best_p
integer,allocatable :: ele_sup(:),bi_sup(:),bj_sup(:),bsh_sup(:,:),bo_sup(:)
integer,allocatable :: fchg_sup(:),mtype_sup(:),unit_edge_map(:)
real*8,allocatable :: xyz_sup(:,:),blen_sup(:),mfchg_sup(:),q_sup(:)
logical,allocatable :: aarom_sup(:),barom_sup(:),blong_sup(:)
real*8 :: cellv_sup(3,3),shift_vec(3)

nbond = 0; b_i = 0; b_j = 0; b_shift = 0; bo_kek = 1
fchg_int = 0; atm_arom = .false.; bnd_arom = .false.; b_long = .false.
mmff_type = 0; mmff_fchg = 0.0D0; qarr = 0.0D0
warn_mask = 0; q_nat = chgnet_int; npbci_fb = 0; n_xcell_conn = 0; ierr = 0

call mmff94_load_params(prop_tab,pbci_tab,fcadj_tab,bci_tab,bci_has,sym_tab)

allocate(xyz_ang(3,natm), b_len(maxbond))
xyz_ang = xyz_bohr * b2a_loc
cellv_ang = cellv_bohr * b2a_loc
b_len = 0.0D0

pbc_dim = pbc_dim_in
cell_h = 1.0D30
ginv = 0.0D0
if (pbc_dim > 0) then
    call mmff94_pbc_metric(pbc_dim, cellv_ang, ginv, cell_h, pbc_ok)
    if (.not. pbc_ok) pbc_dim = 0
end if

! Step 1: Perceive covalent connectivity (0D, 1D/2D/3D PBC, or cross-cell connmat)
call mmff94_perceive_conn_pbc(natm,eleidx,xyz_ang,skip_metal_bonds, &
     pbc_dim,cellv_ang,ginv,cell_h,use_conn_in,conn_dim,conn_in,maxbond, &
     nbond,b_i,b_j,b_shift,b_len,b_long,n_xcell_conn,ierr)
if (ierr /= 0) then
    deallocate(xyz_ang, b_len)
    return
end if

! Step 2: Check whether a small covalently bonded periodic cell needs minimal supercell expansion
rep = 1
rep_min = 1
if (pbc_dim > 0 .and. nbond > 0) then
    axis_bonded = .false.
    axis_self = .false.
    axis_multi = .false.
    has_self_or_multi = .false.
    do k = 1, nbond
        do p = 1, pbc_dim
            if (b_shift(p, k) /= 0) axis_bonded(p) = .true.
        end do
        if (b_i(k) == b_j(k)) then
            has_self_or_multi = .true.
            do p = 1, pbc_dim
                if (b_shift(p, k) /= 0) axis_self(p) = .true.
            end do
        end if
    end do
    do k = 1, nbond - 1
        do k2 = k + 1, nbond
            if (b_i(k) == b_i(k2) .and. b_j(k) == b_j(k2)) then
                has_self_or_multi = .true.
                do p = 1, pbc_dim
                    if (b_shift(p, k) /= b_shift(p, k2)) axis_multi(p) = .true.
                end do
            end if
        end do
    end do

    do p = 1, pbc_dim
        if (.not. axis_bonded(p)) cycle
        if (axis_self(p)) then
            rep_min(p) = 3
        else if (axis_multi(p)) then
            rep_min(p) = 2
        else
            rep_min(p) = 1
        end if
        if (cell_h(p) < 10.0D0 .or. axis_self(p) .or. axis_multi(p)) then
            rep(p) = max(3, ceiling(10.0D0 / max(0.5D0, cell_h(p))))
        end if
    end do

    ! Keep supercell size tractable for very large unit cells with one short axis
    do while (natm * rep(1) * rep(2) * rep(3) > 1500)
        best_p = 0
        do p = 1, pbc_dim
            if (rep(p) > rep_min(p)) then
                if (best_p == 0) then
                    best_p = p
                else if (rep(p) > rep(best_p)) then
                    best_p = p
                end if
            end if
        end do
        if (best_p == 0) exit
        rep(best_p) = rep(best_p) - 1
    end do

    ! Ensure even electron count in replicated supercell if unit cell had odd electron count
    n_cells = rep(1) * rep(2) * rep(3)
    if (n_cells > 1 .and. mod(sum(eleidx) - chgnet_int, 2) /= 0 .and. mod(n_cells, 2) /= 0) then
        best_p = 0
        do p = 1, pbc_dim
            if (rep(p) > 1) then
                if (best_p == 0) then
                    best_p = p
                else if (rep(p) < rep(best_p)) then
                    best_p = p
                end if
            end if
        end do
        if (best_p > 0) then
            if (natm * (n_cells / rep(best_p)) * (rep(best_p) + 1) <= 2000) then
                rep(best_p) = rep(best_p) + 1
            end if
        end if
    end if
end if

n_cells = rep(1) * rep(2) * rep(3)

if (n_cells == 1) then
    call calcMMFF94_graph_solve(natm,eleidx,xyz_ang,chgnet_int,pbc_dim,cellv_ang, &
         nbond,b_i(1:max(1,nbond)),b_j(1:max(1,nbond)),b_shift(:,1:max(1,nbond)), &
         b_len(1:max(1,nbond)),b_long(1:max(1,nbond)), &
         prop_tab,pbci_tab,fcadj_tab,bci_tab,bci_has, &
         bo_kek(1:max(1,nbond)),fchg_int,atm_arom,bnd_arom(1:max(1,nbond)), &
         mmff_type,mmff_fchg,qarr,warn_mask,q_nat,npbci_fb,ierr)
else
    ! Build minimal periodic supercell (origin cell (0,0,0) occupies indices 1..natm)
    n_sup = natm * n_cells
    nb_sup = nbond * n_cells
    allocate(ele_sup(n_sup), xyz_sup(3,n_sup), fchg_sup(n_sup), mtype_sup(n_sup))
    allocate(mfchg_sup(n_sup), q_sup(n_sup), aarom_sup(n_sup))
    allocate(bi_sup(max(1,nb_sup)), bj_sup(max(1,nb_sup)), bsh_sup(3,max(1,nb_sup)))
    allocate(blen_sup(max(1,nb_sup)), blong_sup(max(1,nb_sup)))
    allocate(bo_sup(max(1,nb_sup)), barom_sup(max(1,nb_sup)), unit_edge_map(max(1,nbond)))

    cellv_sup = cellv_ang
    do p = 1, pbc_dim
        cellv_sup(:, p) = dble(rep(p)) * cellv_ang(:, p)
    end do

    do c3 = 0, rep(3) - 1
        do c2 = 0, rep(2) - 1
            do c1 = 0, rep(1) - 1
                cell_id = (c3 * rep(2) + c2) * rep(1) + c1
                shift_vec = dble(c1) * cellv_ang(:,1) + dble(c2) * cellv_ang(:,2) + dble(c3) * cellv_ang(:,3)
                do i = 1, natm
                    idx_u = cell_id * natm + i
                    ele_sup(idx_u) = eleidx(i)
                    xyz_sup(:, idx_u) = xyz_ang(:, i) + shift_vec(:)
                end do
            end do
        end do
    end do

    e_sup = 0
    unit_edge_map = 1
    do c3 = 0, rep(3) - 1
        do c2 = 0, rep(2) - 1
            do c1 = 0, rep(1) - 1
                cell_id = (c3 * rep(2) + c2) * rep(1) + c1
                do k = 1, nbond
                    t1 = c1 + b_shift(1, k)
                    t2 = c2 + b_shift(2, k)
                    t3 = c3 + b_shift(3, k)
                    w1 = modulo(t1, rep(1)); s1 = (t1 - w1) / rep(1)
                    w2 = modulo(t2, rep(2)); s2 = (t2 - w2) / rep(2)
                    w3 = modulo(t3, rep(3)); s3 = (t3 - w3) / rep(3)
                    idx_u = cell_id * natm + b_i(k)
                    idx_v = ((w3 * rep(2) + w2) * rep(1) + w1) * natm + b_j(k)
                    e_sup = e_sup + 1
                    if (idx_u <= idx_v) then
                        bi_sup(e_sup) = idx_u
                        bj_sup(e_sup) = idx_v
                        bsh_sup(1, e_sup) = s1
                        bsh_sup(2, e_sup) = s2
                        bsh_sup(3, e_sup) = s3
                    else
                        bi_sup(e_sup) = idx_v
                        bj_sup(e_sup) = idx_u
                        bsh_sup(1, e_sup) = -s1
                        bsh_sup(2, e_sup) = -s2
                        bsh_sup(3, e_sup) = -s3
                    end if
                    blen_sup(e_sup) = b_len(k)
                    blong_sup(e_sup) = b_long(k)
                    if (cell_id == 0) unit_edge_map(k) = e_sup
                end do
            end do
        end do
    end do

    chg_sup = chgnet_int * n_cells
    call calcMMFF94_graph_solve(n_sup,ele_sup,xyz_sup,chg_sup,pbc_dim,cellv_sup, &
         nb_sup,bi_sup,bj_sup,bsh_sup,blen_sup,blong_sup, &
         prop_tab,pbci_tab,fcadj_tab,bci_tab,bci_has, &
         bo_sup,fchg_sup,aarom_sup,barom_sup, &
         mtype_sup,mfchg_sup,q_sup,warn_mask,q_nat_sup,npbci_sup,ierr)

    ! Map supercell results back to the unit cell (averaging charges across periodic images)
    mmff_fchg = 0.0D0
    qarr = 0.0D0
    do i = 1, natm
        mmff_type(i) = mtype_sup(i)
        fchg_int(i) = fchg_sup(i)
        atm_arom(i) = aarom_sup(i)
        do cell_id = 0, n_cells - 1
            idx_u = cell_id * natm + i
            mmff_fchg(i) = mmff_fchg(i) + mfchg_sup(idx_u)
            qarr(i) = qarr(i) + q_sup(idx_u)
        end do
        mmff_fchg(i) = mmff_fchg(i) / dble(n_cells)
        qarr(i) = qarr(i) / dble(n_cells)
    end do
    do k = 1, nbond
        bo_kek(k) = bo_sup(unit_edge_map(k))
        bnd_arom(k) = barom_sup(unit_edge_map(k))
    end do
    q_nat = nint(dble(q_nat_sup) / dble(n_cells))
    npbci_fb = nint(dble(npbci_sup) / dble(n_cells))

    deallocate(ele_sup,xyz_sup,fchg_sup,mtype_sup,mfchg_sup,q_sup,aarom_sup)
    deallocate(bi_sup,bj_sup,bsh_sup,blen_sup,blong_sup,bo_sup,barom_sup,unit_edge_map)
end if

deallocate(xyz_ang, b_len)
end subroutine


!!---- Solve MMFF94 bond orders, formal charges, rings, aromaticity, atom types,
!!     and partial charges on a simple (no self/parallel edges) molecular or periodic graph.
subroutine calcMMFF94_graph_solve(natm,eleidx,xyz_ang,chgnet_int,pbc_dim,cellv_ang, &
                                  nbond,b_i,b_j,b_shift,b_len,b_long, &
                                  prop_tab,pbci_tab,fcadj_tab,bci_tab,bci_has, &
                                  bo_kek,fchg_int,atm_arom,bnd_arom, &
                                  mmff_type,mmff_fchg,qarr,warn_mask,q_nat,npbci_fb,ierr)
implicit none
integer,intent(in) :: natm,eleidx(natm),chgnet_int,pbc_dim,nbond
real*8,intent(in) :: xyz_ang(3,natm),cellv_ang(3,3)
integer,intent(in) :: b_i(max(1,nbond)),b_j(max(1,nbond)),b_shift(3,max(1,nbond))
real*8,intent(in) :: b_len(max(1,nbond))
logical,intent(in) :: b_long(max(1,nbond))
integer,intent(in) :: prop_tab(8,99)
real*8,intent(in) :: pbci_tab(99),fcadj_tab(99),bci_tab(0:1,99,99)
logical,intent(in) :: bci_has(0:1,99,99)
integer,intent(out) :: bo_kek(max(1,nbond)),fchg_int(natm),mmff_type(natm)
logical,intent(out) :: atm_arom(natm),bnd_arom(max(1,nbond))
real*8,intent(out) :: mmff_fchg(natm),qarr(natm)
integer,intent(out) :: warn_mask,q_nat,npbci_fb,ierr

integer,parameter :: maxnb = 12, maxrlen = 32
integer,allocatable :: nnb(:),nb_atm(:,:),nb_bnd(:,:)
integer :: maxring,nring,ierr_type
integer,allocatable :: ring_len(:),ring_atms(:,:)
logical,allocatable :: ring_arom(:)

bo_kek = 1; fchg_int = 0; atm_arom = .false.; bnd_arom = .false.
mmff_type = 0; mmff_fchg = 0.0D0; qarr = 0.0D0
warn_mask = 0; q_nat = chgnet_int; npbci_fb = 0; ierr = 0

call mmff94_perceive_3d(natm,eleidx,xyz_ang,chgnet_int,pbc_dim,cellv_ang, &
     nbond,b_i,b_j,b_shift,b_len,b_long,bo_kek,fchg_int,warn_mask,q_nat)

call mmff94_cleanup_hypervalent(natm,eleidx,nbond,b_i,b_j,bo_kek,fchg_int)

allocate(nnb(natm), nb_atm(maxnb, natm), nb_bnd(maxnb, natm))
call mmff94_build_adj(natm,nbond,b_i,b_j,maxnb,nnb,nb_atm,nb_bnd)

maxring = max(512, 8 * natm)
allocate(ring_len(maxring), ring_atms(maxrlen, maxring), ring_arom(maxring))

call mmff94_find_rings(natm,nbond,b_i,b_j,b_shift,b_long,maxnb,nnb,nb_atm,nb_bnd, &
                       maxring,maxrlen,nring,ring_len,ring_atms)
call mmff94_set_aromaticity(natm,eleidx,nbond,b_i,b_j,bo_kek,fchg_int, &
     maxnb,nnb,nb_atm,nb_bnd,nring,ring_len,ring_atms,maxrlen, &
     atm_arom,bnd_arom,ring_arom)
call mmff94_assign_types(natm,eleidx,nbond,b_i,b_j,bo_kek,fchg_int, &
     maxnb,nnb,nb_atm,nb_bnd,nring,ring_len,ring_atms,maxrlen, &
     atm_arom,bnd_arom,ring_arom,mmff_type,ierr_type)

if (ierr_type == 0) then
    call mmff94_compute_charges(natm,eleidx,nbond,b_i,b_j,bo_kek,fchg_int, &
         maxnb,nnb,nb_atm,nb_bnd,nring,ring_len,ring_atms,maxrlen, &
         atm_arom,bnd_arom,mmff_type,prop_tab,pbci_tab,fcadj_tab,bci_tab,bci_has, &
         mmff_fchg,qarr,npbci_fb)
else
    ierr = 1
end if

deallocate(nnb, nb_atm, nb_bnd, ring_len, ring_atms, ring_arom)
end subroutine


!!---- Map perceived MMFF94 / topological information to TRIPOS Sybyl atom types
!!     and TRIPOS bond types ('1', '2', '3', 'ar', 'am') for .mol2 export.
subroutine mmff94_to_sybyl(natm,eleidx,elename,maxbond,nbond,b_i,b_j,bo_kek,atm_arom,bnd_arom, &
                           mmff_type,syb_atm,syb_bnd)
implicit none
integer,intent(in) :: natm,eleidx(natm),maxbond,nbond,b_i(maxbond),b_j(maxbond),bo_kek(maxbond)
character(len=2),intent(in) :: elename(natm)
logical,intent(in) :: atm_arom(natm),bnd_arom(maxbond)
integer,intent(in) :: mmff_type(natm)
character(len=6),intent(out) :: syb_atm(natm)
character(len=2),intent(out) :: syb_bnd(maxbond)

integer,parameter :: maxnb = 12
integer :: nnb(natm),nb_atm(maxnb,natm),nb_bnd(maxnb,natm)
integer :: i,k,u,v,at,z,nTermO,k2,v2
logical :: has_dbl,has_trp,adj_co_cs,u_co,v_co

call mmff94_build_adj(natm,nbond,b_i,b_j,maxnb,nnb,nb_atm,nb_bnd)

do i = 1, natm
    z = eleidx(i)
    at = mmff_type(i)
    has_dbl = .false.; has_trp = .false.
    do k = 1, nnb(i)
        if (bo_kek(nb_bnd(k, i)) == 2) has_dbl = .true.
        if (bo_kek(nb_bnd(k, i)) == 3) has_trp = .true.
    end do

    select case (z)
    case (1)
        syb_atm(i) = "H     "
    case (6)
        if (at == 57 .or. at == 80) then
            syb_atm(i) = "C.cat "
        else if (atm_arom(i)) then
            syb_atm(i) = "C.ar  "
        else if (nnb(i) == 4) then
            syb_atm(i) = "C.3   "
        else if (nnb(i) == 3) then
            syb_atm(i) = "C.2   "
        else if (nnb(i) <= 2) then
            syb_atm(i) = "C.1   "
        else
            syb_atm(i) = "C.3   "
        end if
    case (7)
        if (at == 34 .or. at == 68 .or. nnb(i) == 4) then
            syb_atm(i) = "N.4   "
        else if (at == 38 .or. at == 58 .or. at == 65 .or. at == 66 .or. &
                 at == 69 .or. at == 76 .or. at == 79 .or. at == 82) then
            syb_atm(i) = "N.ar  "
        else if (at == 10) then
            ! Distinguish true amide N (N.am) from hydrazone/urea-like N.pl3
            adj_co_cs = .false.
            do k = 1, nnb(i)
                v = nb_atm(k, i)
                if (eleidx(v) == 6) then
                    do k2 = 1, nnb(v)
                        v2 = nb_atm(k2, v)
                        if ((eleidx(v2) == 8 .or. eleidx(v2) == 16) .and. &
                            bo_kek(nb_bnd(k2, v)) == 2) adj_co_cs = .true.
                    end do
                end if
            end do
            if (adj_co_cs) then
                syb_atm(i) = "N.am  "
            else
                syb_atm(i) = "N.pl3 "
            end if
        else if (at == 39 .or. at == 40 .or. at == 43 .or. at == 45 .or. &
                 at == 54 .or. at == 55 .or. at == 56 .or. at == 67 .or. at == 81) then
            syb_atm(i) = "N.pl3 "
        else if (at == 42 .or. at == 53 .or. at == 61 .or. has_trp) then
            syb_atm(i) = "N.1   "
        else if (at == 9 .or. at == 46 .or. at == 47 .or. at == 48 .or. has_dbl) then
            syb_atm(i) = "N.2   "
        else
            syb_atm(i) = "N.3   "
        end if
    case (8)
        if (at == 32 .and. nnb(i) == 1) then
            v = nb_atm(1, i)
            nTermO = 0
            do k2 = 1, nnb(v)
                v2 = nb_atm(k2, v)
                if (eleidx(v2) == 8 .and. nnb(v2) == 1) nTermO = nTermO + 1
            end do
            if (nTermO >= 2 .and. (eleidx(v) == 6 .or. eleidx(v) == 15 .or. eleidx(v) == 16)) then
                syb_atm(i) = "O.co2 "
            else
                syb_atm(i) = "O.2   "
            end if
        else if (at == 7 .or. (nnb(i) == 1 .and. has_dbl)) then
            syb_atm(i) = "O.2   "
        else
            syb_atm(i) = "O.3   "
        end if
    case (16)
        if (at == 18) then
            syb_atm(i) = "S.o2  "
        else if (at == 17 .or. at == 73 .or. at == 74) then
            syb_atm(i) = "S.o   "
        else if (at == 16 .or. at == 44 .or. has_dbl) then
            syb_atm(i) = "S.2   "
        else
            syb_atm(i) = "S.3   "
        end if
    case (15)
        syb_atm(i) = "P.3   "
    case default
        syb_atm(i) = adjustl(elename(i))//"    "
    end select
end do

do k = 1, nbond
    u = b_i(k); v = b_j(k)
    if (bnd_arom(k)) then
        syb_bnd(k) = "ar"
    else if ((syb_atm(u) == "C.cat " .and. syb_atm(v) == "N.pl3 ") .or. &
             (syb_atm(v) == "C.cat " .and. syb_atm(u) == "N.pl3 ")) then
        syb_bnd(k) = "ar"
    else if ((mmff_type(u) == 41 .and. syb_atm(v) == "O.co2 ") .or. &
             (mmff_type(v) == 41 .and. syb_atm(u) == "O.co2 ")) then
        syb_bnd(k) = "ar"
    else if (bo_kek(k) == 1 .and. ((syb_atm(u) == "N.am  " .and. eleidx(v) == 6) .or. &
                                   (syb_atm(v) == "N.am  " .and. eleidx(u) == 6))) then
        u_co = .false.; v_co = .false.
        if (eleidx(u) == 6) then
            do i = 1, nnb(u)
                if ((eleidx(nb_atm(i,u)) == 8 .or. eleidx(nb_atm(i,u)) == 16) .and. &
                    bo_kek(nb_bnd(i,u)) == 2) u_co = .true.
            end do
        end if
        if (eleidx(v) == 6) then
            do i = 1, nnb(v)
                if ((eleidx(nb_atm(i,v)) == 8 .or. eleidx(nb_atm(i,v)) == 16) .and. &
                    bo_kek(nb_bnd(i,v)) == 2) v_co = .true.
            end do
        end if
        if (u_co .or. v_co) then
            syb_bnd(k) = "am"
        else
            syb_bnd(k) = "1 "
        end if
    else if (bo_kek(k) == 2) then
        syb_bnd(k) = "2 "
    else if (bo_kek(k) == 3) then
        syb_bnd(k) = "3 "
    else
        syb_bnd(k) = "1 "
    end if
end do
end subroutine


!!---- Official MMFF94 parameter tables (MMFFPROP, MMFFPBCI, MMFFCHG, symbols)
!! Source: T. A. Halgren, J. Comput. Chem., 17, 490-641 (1996); CCL MMFF94 archive
subroutine mmff94_load_params(prop_tab,pbci_tab,fcadj_tab,bci_tab,bci_has,sym_tab)
implicit none
integer,intent(out) :: prop_tab(8,99)
real*8,intent(out) :: pbci_tab(99),fcadj_tab(99)
real*8,intent(out) :: bci_tab(0:1,99,99)
logical,intent(out) :: bci_has(0:1,99,99)
character(len=6),intent(out) :: sym_tab(99)
integer :: k,bt,ti,tj

integer,parameter :: nprop = 95
integer,parameter :: prop_id(nprop) = [ &
   1, 2, 3, 4, 5, 6, 7, 8, 9,10,11,12,13,14,15,16, &
  17,18,19,20,21,22,23,24,25,26,27,28,29,30,31,32, &
  33,34,35,36,37,38,39,40,41,42,43,44,45,46,47,48, &
  49,50,51,52,53,54,55,56,57,58,59,60,61,62,63,64, &
  65,66,67,68,69,70,71,72,73,74,75,76,77,78,79,80, &
  81,82,87,88,89,90,91,92,93,94,95,96,97,98,99 ]
integer,parameter :: prop_dat(8,nprop) = reshape([ &
   6, 4, 4, 0, 0, 0, 0, 0, &
   6, 3, 4, 0, 2, 0, 0, 1, &
   6, 3, 4, 0, 2, 0, 0, 1, &
   6, 2, 4, 0, 3, 0, 1, 1, &
   1, 1, 1, 0, 0, 0, 0, 0, &
   8, 2, 2, 1, 0, 0, 0, 0, &
   8, 1, 2, 0, 2, 0, 0, 0, &
   7, 3, 3, 1, 0, 0, 0, 0, &
   7, 2, 3, 0, 2, 0, 0, 1, &
   7, 3, 3, 1, 1, 0, 0, 0, &
   9, 1, 1, 1, 0, 0, 0, 0, &
  17, 1, 1, 1, 0, 0, 0, 0, &
  35, 1, 1, 1, 0, 0, 0, 0, &
  53, 1, 1, 1, 0, 0, 0, 0, &
  16, 2, 2, 1, 0, 0, 0, 0, &
  16, 1, 2, 0, 2, 0, 0, 0, &
  16, 3, 4, 0, 2, 0, 0, 0, &
  16, 4, 4, 0, 0, 0, 0, 0, &
  14, 4, 4, 0, 0, 0, 0, 0, &
   6, 4, 4, 0, 0, 0, 0, 0, &
   1, 1, 1, 0, 0, 0, 0, 0, &
   6, 4, 4, 0, 0, 0, 0, 0, &
   1, 1, 1, 0, 0, 0, 0, 0, &
   1, 1, 1, 0, 0, 0, 0, 0, &
  15, 4, 4, 0, 0, 0, 0, 0, &
  15, 3, 3, 1, 0, 0, 0, 0, &
   1, 1, 1, 0, 0, 0, 0, 0, &
   1, 1, 1, 0, 0, 0, 0, 0, &
   1, 1, 1, 0, 0, 0, 0, 0, &
   6, 3, 4, 0, 2, 0, 0, 1, &
   1, 1, 1, 0, 0, 0, 0, 0, &
   8, 1,12, 1, 1, 0, 0, 0, &
   1, 1, 1, 0, 0, 0, 0, 0, &
   7, 4, 4, 0, 0, 0, 0, 0, &
   8, 1, 1, 1, 1, 0, 0, 0, &
   1, 1, 1, 0, 0, 0, 0, 0, &
   6, 3, 4, 0, 2, 1, 0, 1, &
   7, 2, 3, 0, 2, 1, 0, 0, &
   7, 3, 3, 1, 1, 1, 0, 1, &
   7, 3, 3, 1, 0, 0, 0, 0, &
   6, 3, 4, 0, 1, 0, 0, 0, &
   7, 1, 3, 0, 3, 0, 0, 0, &
   7, 3, 3, 1, 0, 0, 0, 0, &
  16, 2, 2, 1, 1, 1, 0, 0, &
   7, 3, 4, 0, 2, 0, 0, 0, &
   7, 2, 3, 0, 2, 0, 0, 0, &
   7, 1, 2, 0, 2, 0, 0, 0, &
   7, 2, 2, 0, 0, 0, 0, 0, &
   8, 3, 3, 0, 0, 0, 0, 0, &
   1, 1, 1, 0, 0, 0, 0, 0, &
   8, 2, 3, 0, 2, 0, 0, 0, &
   1, 1, 1, 0, 0, 0, 0, 0, &
   7, 2, 4, 0, 2, 0, 1, 0, &
   7, 3, 4, 0, 2, 0, 0, 1, &
   7, 3,34, 0, 1, 0, 0, 0, &
   7, 3,34, 0, 1, 0, 0, 0, &
   6, 3, 4, 0, 2, 0, 0, 1, &
   7, 3, 4, 0, 1, 1, 0, 1, &
   8, 2, 2, 1, 1, 1, 0, 0, &
   6, 1, 3, 0, 3, 0, 0, 0, &
   7, 2, 4, 0, 3, 0, 1, 0, &
   7, 2, 2, 1, 0, 0, 0, 0, &
   6, 3, 4, 0, 2, 1, 0, 1, &
   6, 3, 4, 0, 2, 1, 0, 1, &
   7, 2, 3, 0, 2, 1, 0, 0, &
   7, 2, 3, 0, 2, 1, 0, 0, &
   7, 3, 4, 0, 2, 0, 0, 1, &
   7, 4, 4, 0, 0, 0, 0, 0, &
   7, 3, 4, 0, 1, 1, 0, 0, &
   8, 2, 2, 1, 0, 0, 0, 0, &
   1, 1, 1, 0, 0, 0, 0, 0, &
  16, 1, 1, 1, 1, 0, 0, 0, &
  16, 3, 3, 0, 0, 0, 0, 0, &
  16, 2, 4, 0, 2, 0, 0, 0, &
  15, 2, 3, 0, 2, 0, 0, 1, &
   7, 2, 2, 1, 0, 0, 0, 0, &
  17, 4, 4, 0, 0, 0, 0, 0, &
   6, 3, 4, 0, 2, 1, 0, 1, &
   7, 2, 3, 0, 2, 1, 0, 0, &
   6, 3, 4, 0, 2, 0, 0, 1, &
   7, 3, 4, 0, 1, 1, 0, 1, &
   7, 3, 4, 0, 1, 1, 0, 0, &
  26, 0, 0, 0, 0, 0, 0, 0, &
  26, 0, 0, 0, 0, 0, 0, 0, &
   9, 0, 0, 0, 0, 0, 0, 0, &
  17, 0, 0, 0, 0, 0, 0, 0, &
  35, 0, 0, 0, 0, 0, 0, 0, &
   3, 0, 0, 0, 0, 0, 0, 0, &
  11, 0, 0, 0, 0, 0, 0, 0, &
  19, 0, 0, 0, 0, 0, 0, 0, &
  30, 0, 0, 0, 0, 0, 0, 0, &
  20, 0, 0, 0, 0, 0, 0, 0, &
  29, 0, 0, 0, 0, 0, 0, 0, &
  29, 0, 0, 0, 0, 0, 0, 0, &
  12, 0, 0, 0, 0, 0, 0, 0 ], [8,nprop])

integer,parameter :: npbci = 99
integer,parameter :: pbci_id(npbci) = [ &
   1, 2, 3, 4, 5, 6, 7, 8, 9,10,11,12,13,14,15,16, &
  17,18,19,20,21,22,23,24,25,26,27,28,29,30,31,32, &
  33,34,35,36,37,38,39,40,41,42,43,44,45,46,47,48, &
  49,50,51,52,53,54,55,56,57,58,59,60,61,62,63,64, &
  65,66,67,68,69,70,71,72,73,74,75,76,77,78,79,80, &
  81,82,83,84,85,86,87,88,89,90,91,92,93,94,95,96, &
  97,98,99 ]
real*8,parameter :: pbci_dat(npbci) = [ &
  0.0000D0,-0.1350D0,-0.0950D0,-0.2000D0,-0.0230D0,-0.2430D0,-0.6870D0,-0.2530D0, &
  -0.3060D0,-0.2440D0,-0.3170D0,-0.3040D0,-0.2380D0,-0.2080D0,-0.2360D0,-0.4750D0, &
  -0.1910D0,-0.1180D0,0.0940D0,-0.0190D0,0.1570D0,-0.0950D0,0.1930D0,0.2570D0, &
  0.0120D0,-0.1420D0,0.0940D0,0.0580D0,0.2070D0,-0.1660D0,0.1610D0,-0.7320D0, &
  0.2570D0,-0.4910D0,-0.4560D0,-0.0310D0,-0.1270D0,-0.4370D0,-0.1040D0,-0.2640D0, &
  0.0520D0,-0.7570D0,-0.3260D0,-0.2370D0,-0.2600D0,-0.4290D0,-0.4180D0,-0.5250D0, &
  -0.2830D0,0.2840D0,-1.0460D0,-0.5460D0,-0.0480D0,-0.4240D0,-0.4760D0,-0.4380D0, &
  -0.1050D0,-0.4880D0,-0.3370D0,-0.6350D0,-0.2650D0,-0.1250D0,-0.1800D0,-0.1810D0, &
  -0.4750D0,-0.4670D0,-0.0990D0,-0.1350D0,-0.0990D0,-0.2690D0,-0.0710D0,-0.5800D0, &
  -0.2000D0,-0.3010D0,-0.2550D0,-0.5680D0,-0.2820D0,-0.1680D0,-0.4710D0,-0.1440D0, &
  -0.5140D0,-0.0990D0,0.0000D0,0.0000D0,0.0000D0,0.0000D0,0.0000D0,0.0000D0, &
  0.0000D0,0.0000D0,0.0000D0,1.0000D0,1.0000D0,1.0000D0,2.0000D0,2.0000D0, &
  1.0000D0,2.0000D0,0.0000D0 ]
real*8,parameter :: fcadj_dat(npbci) = [ &
  0.0000D0,0.0000D0,0.0000D0,0.0000D0,0.0000D0,0.0000D0,0.0000D0,0.0000D0, &
  0.0000D0,0.0000D0,0.0000D0,0.0000D0,0.0000D0,0.0000D0,0.0000D0,0.0000D0, &
  0.0000D0,0.0000D0,0.0000D0,0.0000D0,0.0000D0,0.0000D0,0.0000D0,0.0000D0, &
  0.0000D0,0.0000D0,0.0000D0,0.0000D0,0.0000D0,0.0000D0,0.0000D0,0.5000D0, &
  0.0000D0,0.0000D0,0.5000D0,0.0000D0,0.0000D0,0.0000D0,0.0000D0,0.0000D0, &
  0.0000D0,0.0000D0,0.0000D0,0.0000D0,0.0000D0,0.0000D0,0.0000D0,0.0000D0, &
  0.0000D0,0.0000D0,0.0000D0,0.0000D0,0.0000D0,0.0000D0,0.0000D0,0.0000D0, &
  0.0000D0,0.0000D0,0.0000D0,0.0000D0,0.0000D0,0.2500D0,0.0000D0,0.0000D0, &
  0.0000D0,0.0000D0,0.0000D0,0.0000D0,0.0000D0,0.0000D0,0.0000D0,0.5000D0, &
  0.0000D0,0.0000D0,0.0000D0,0.2500D0,0.0000D0,0.0000D0,0.0000D0,0.0000D0, &
  0.0000D0,0.0000D0,0.0000D0,0.0000D0,0.0000D0,0.0000D0,0.0000D0,0.0000D0, &
  0.0000D0,0.0000D0,0.0000D0,0.0000D0,0.0000D0,0.0000D0,0.0000D0,0.0000D0, &
  0.0000D0,0.0000D0,0.0000D0 ]

integer,parameter :: nbci = 498
integer,parameter :: bci_bt(nbci) = [ &
  0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0, &
  0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0, &
  1,1,0,1,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,1, &
  0,0,0,0,0,0,0,0,1,1,1,0,1,1,1,0,0,0,0,1,0,0,0,0, &
  0,0,0,0,0,0,1,0,1,1,0,0,0,0,0,0,0,0,1,0,0,1,1,0, &
  1,1,0,0,0,1,1,0,0,0,0,1,0,0,0,0,0,1,0,0,0,1,1,0, &
  0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0, &
  0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0, &
  0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0, &
  0,1,1,0,0,0,0,0,0,0,1,0,1,1,0,1,1,0,0,0,0,0,0,0, &
  0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0, &
  0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0, &
  0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0, &
  0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0, &
  0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0, &
  1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,4,0,0,1,0, &
  0,1,0,0,0,0,0,0,0,1,0,1,4,0,0,0,1,0,1,1,0,0,0,1, &
  0,0,0,0,0,1,0,0,0,1,0,1,0,0,0,0,0,0,0,0,0,0,0,0, &
  0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,4, &
  1,1,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0, &
  0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0 ]
integer,parameter :: bci_i(nbci) = [ &
   1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, &
   1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, &
   1, 1, 1, 1, 1, 1, 1, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, &
   2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, &
   2, 2, 2, 2, 2, 3, 3, 3, 3, 3, 3, 3, 3, 3, 3, 3, 3, 3, 3, 3, &
   3, 3, 3, 3, 3, 3, 3, 3, 3, 3, 3, 3, 3, 3, 3, 3, 3, 3, 3, 3, &
   3, 3, 3, 3, 3, 3, 3, 4, 4, 4, 4, 4, 4, 4, 4, 4, 4, 4, 4, 4, &
   4, 4, 4, 5, 5, 5, 5, 5, 5, 5, 5, 5, 5, 5, 6, 6, 6, 6, 6, 6, &
   6, 6, 6, 6, 6, 6, 6, 6, 6, 6, 6, 6, 6, 6, 6, 6, 6, 6, 6, 6, &
   6, 6, 6, 7, 7, 7, 8, 8, 8, 8, 8, 8, 8, 8, 8, 8, 8, 8, 8, 8, &
   8, 8, 8, 8, 8, 8, 9, 9, 9, 9, 9, 9, 9, 9, 9, 9, 9, 9, 9, 9, &
   9, 9, 9, 9, 9, 9, 9, 9, 9, 9, 9, 9, 9,10,10,10,10,10,10,10, &
  10,10,10,10,10,10,10,10,10,10,10,10,11,11,11,11,11,11,12,12, &
  12,12,12,12,12,12,12,12,12,12,13,13,13,13,14,14,15,15,15,15, &
  15,15,15,15,15,15,15,15,15,15,15,16,17,17,17,17,17,18,18,18, &
  18,18,18,18,18,18,18,18,18,18,18,19,19,19,19,19,19,20,20,20, &
  20,20,20,20,20,20,20,20,22,22,22,22,22,22,22,22,23,23,23,23, &
  25,25,25,25,25,25,25,25,25,25,26,26,26,26,26,28,28,28,30,30, &
  30,31,32,32,32,32,32,32,32,32,34,34,34,35,35,36,36,36,36,36, &
  36,37,37,37,37,37,37,37,37,37,37,37,37,37,37,37,37,37,37,37, &
  37,37,37,37,37,37,37,37,38,38,38,38,38,39,39,39,39,39,39,39, &
  39,39,40,40,40,40,40,40,40,41,41,41,41,41,42,43,43,43,44,44, &
  44,44,45,45,45,47,49,51,55,55,55,55,56,56,56,57,57,57,58,58, &
  59,59,59,59,59,60,62,62,63,63,63,63,63,63,63,64,64,64,64,64, &
  64,65,65,65,65,66,66,66,71,72,76,76,78,78,78,78,79,80 ]
integer,parameter :: bci_j(nbci) = [ &
   1, 2, 3, 4, 5, 6, 8, 9,10,11,12,13,14,15,17,18,19,20,22,25, &
  26,34,35,37,39,40,41,43,45,46,54,55,56,57,58,61,62,63,64,67, &
  68,72,73,75,78,80,81, 2, 2, 3, 4, 4, 5, 6, 9,10,11,12,13,14, &
  15,17,18,19,20,22,25,30,34,35,37,39,40,41,43,45,46,55,56,62, &
  63,64,67,72,81, 3, 4, 5, 6, 7, 9, 9,10,11,12,15,16,17,18,20, &
  22,25,30,35,37,39,40,41,43,45,48,51,53,54,54,55,56,57,58,62, &
  63,64,67,74,75,78,80, 5, 6, 7, 9, 9,10,15,20,22,30,37,40,42, &
  43,63,64,19,20,22,30,37,41,57,63,64,78,80, 6, 8, 9,10,15,17, &
  18,19,20,21,22,24,25,26,29,30,33,37,39,40,41,43,45,54,55,57, &
  58,63,64,17,46,74, 8, 9,10,12,15,17,19,20,22,23,25,26,34,39, &
  40,43,45,46,55,56, 9,10,12,15,18,19,20,25,27,34,35,37,39,40, &
  41,45,53,54,55,56,57,62,63,64,67,78,81,10,13,14,15,17,20,22, &
  25,26,28,34,35,37,39,40,41,45,63,64,20,22,25,26,37,40,15,18, &
  19,20,22,25,26,37,40,57,63,64,20,22,37,64,20,37,15,18,19,20, &
  22,25,26,30,37,40,43,57,63,64,71,16,17,20,22,37,43,18,20,22, &
  32,37,39,43,48,55,58,62,63,64,80,19,20,37,40,63,75,20,22,25, &
  26,30,34,37,40,41,43,45,22,30,34,37,40,41,43,45,39,62,67,68, &
  25,32,37,39,40,43,57,63,71,72,26,34,37,40,71,40,43,48,30,40, &
  67,70,41,45,67,68,69,73,77,82,36,37,43,37,63,54,55,56,58,58, &
  81,37,37,38,39,39,40,41,43,45,46,55,56,57,58,58,58,61,62,63, &
  63,64,64,67,69,78,81,81,38,63,64,69,78,39,40,45,63,63,64,64, &
  65,78,40,45,46,54,63,64,78,41,55,62,72,80,61,43,45,64,63,65, &
  78,80,63,64,78,53,50,52,57,62,64,80,57,63,80,58,63,64,63,64, &
  63,65,78,80,82,61,63,64,63,63,64,66,72,78,81,64,65,66,78,81, &
  82,66,78,81,82,66,78,81,75,73,76,78,78,78,79,81,81,81 ]
real*8,parameter :: bci_v(nbci) = [ &
  0.0000D0,-0.1382D0,-0.0610D0,-0.2000D0,0.0000D0,-0.2800D0,-0.2700D0,-0.2460D0, &
  -0.3001D0,-0.3400D0,-0.2900D0,-0.2300D0,-0.1900D0,-0.2300D0,-0.1935D0,-0.1052D0, &
  0.0805D0,0.0000D0,-0.0950D0,0.0000D0,-0.1669D0,-0.5030D0,-0.4274D0,-0.1435D0, &
  -0.2556D0,-0.3691D0,0.1060D0,-0.3557D0,-0.2402D0,-0.3332D0,-0.3461D0,-0.4895D0, &
  -0.3276D0,-0.1050D0,-0.4880D0,-0.2657D0,-0.2000D0,-0.1800D0,-0.1810D0,-0.0990D0, &
  -0.2560D0,-0.5500D0,-0.0877D0,-0.2550D0,-0.1680D0,-0.1440D0,-0.5140D0,0.0000D0, &
  0.0000D0,-0.0144D0,-0.0650D0,-0.0650D0,0.1500D0,-0.0767D0,-0.1710D0,-0.1090D0, &
  -0.1495D0,-0.1400D0,-0.1100D0,-0.0900D0,-0.1010D0,-0.0560D0,0.0170D0,0.2290D0, &
  0.1160D0,0.0400D0,0.1470D0,-0.0310D0,-0.3560D0,-0.3500D0,0.0284D0,0.0310D0, &
  -0.1000D0,0.2500D0,-0.1910D0,-0.2044D0,-0.2940D0,-0.3410D0,-0.3030D0,-0.0500D0, &
  -0.0450D0,-0.0460D0,0.0360D0,-0.4500D0,-0.3790D0,0.0000D0,-0.1050D0,0.0600D0, &
  -0.1500D0,-0.5700D0,-0.4500D0,-0.2110D0,-0.0600D0,-0.2220D0,-0.2090D0,-0.1410D0, &
  -0.3800D0,-0.0960D0,-0.0230D0,0.0530D0,0.0000D0,0.1070D0,-0.0710D0,-0.3610D0, &
  0.0862D0,-0.0090D0,-0.0500D0,0.1470D0,-0.2363D0,-0.1650D0,-0.4300D0,-0.9500D0, &
  -0.0134D0,-0.4000D0,-0.3290D0,-0.3810D0,-0.3430D0,-0.0100D0,-0.3930D0,-0.0300D0, &
  -0.0850D0,-0.0860D0,-0.0040D0,-0.3190D0,-0.2474D0,-0.0730D0,-0.0490D0,0.1770D0, &
  -0.0430D0,-0.4870D0,-0.3000D0,-0.1060D0,-0.0440D0,-0.0360D0,0.1810D0,0.1050D0, &
  0.0340D0,0.0730D0,-0.0640D0,-0.5571D0,-0.1260D0,0.0200D0,0.0190D0,0.2000D0, &
  0.0000D0,-0.1000D0,-0.1500D0,-0.1500D0,0.2203D0,-0.1500D0,-0.1500D0,-0.1500D0, &
  -0.1500D0,-0.1500D0,0.0000D0,-0.1000D0,-0.0630D0,0.0355D0,0.0070D0,0.0520D0, &
  0.1837D0,0.2974D0,0.2579D0,0.4000D0,0.1480D0,0.5000D0,0.2712D0,0.1010D0, &
  0.4500D0,0.0770D0,0.5000D0,0.0825D0,0.1390D0,-0.0210D0,0.2950D0,-0.0830D0, &
  -0.0090D0,-0.1810D0,-0.2330D0,0.1380D0,-0.2450D0,0.0630D0,0.0620D0,0.5000D0, &
  0.1618D0,0.5000D0,0.0000D0,-0.0530D0,0.0090D0,-0.0510D0,0.0170D0,0.0620D0, &
  0.3470D0,0.2096D0,0.1580D0,0.3600D0,0.2679D0,0.1110D0,-0.2380D0,0.1490D0, &
  -0.0110D0,-0.0730D0,-0.0070D0,-0.1760D0,-0.2230D0,-0.1850D0,0.0000D0,0.0620D0, &
  0.0020D0,0.0700D0,0.1880D0,0.4000D0,0.2870D0,0.3180D0,0.4000D0,-0.1850D0, &
  -0.1500D0,0.1790D0,0.2020D0,0.0420D0,0.3580D0,0.0460D0,0.3179D0,-0.1180D0, &
  -0.1700D0,-0.1320D0,0.2010D0,0.1810D0,0.1260D0,0.1250D0,0.2070D0,0.1380D0, &
  -0.2080D0,0.0000D0,0.0060D0,0.0360D0,0.0080D0,0.0530D0,0.2250D0,0.1490D0, &
  0.2560D0,0.1020D0,0.3700D0,-0.2470D0,-0.2120D0,0.1170D0,0.1400D0,-0.0200D0, &
  0.2960D0,-0.0160D0,0.0640D0,0.0630D0,0.2980D0,0.2317D0,0.3290D0,0.1750D0, &
  0.1900D0,0.0530D0,0.0680D0,0.1860D0,0.3701D0,0.2900D0,0.2273D0,0.3160D0, &
  0.2112D0,0.1770D0,0.0400D0,0.1990D0,0.1240D0,0.1230D0,0.2190D0,0.1430D0, &
  0.1110D0,0.0570D0,0.1890D0,0.0810D0,0.0000D0,0.1180D0,0.3300D0,0.2170D0, &
  0.1410D0,0.2480D0,0.0940D0,0.0700D0,0.1015D0,-0.0280D0,-0.0900D0,0.1310D0, &
  0.0560D0,0.0550D0,0.1800D0,0.0000D0,0.0000D0,0.1720D0,0.0960D0,0.0640D0, &
  -0.1350D0,0.0000D0,0.0990D0,0.0230D0,-0.6500D0,-0.0090D0,0.0140D0,-0.1380D0, &
  -0.5895D0,-0.3580D0,-0.3700D0,0.2099D0,-0.0620D0,-0.0630D0,-0.0260D0,0.0000D0, &
  -0.1130D0,-0.2210D0,-0.3580D0,-0.2740D0,-0.3490D0,0.0000D0,-0.0760D0,0.0310D0, &
  -0.1230D0,-0.1380D0,-0.4720D0,-0.1080D0,-0.2450D0,0.0710D0,-0.3070D0,-0.2410D0, &
  0.0000D0,-0.0710D0,-0.3960D0,-0.0320D0,-0.1690D0,0.1470D0,-0.2310D0,-0.1650D0, &
  -0.2700D0,-0.4000D0,-0.2920D0,-0.3600D0,0.0000D0,-0.7000D0,-0.1390D0,-0.1160D0, &
  -0.2760D0,-0.3380D0,-0.1170D0,-0.1920D0,-0.0362D0,-0.6773D0,0.0000D0,-0.3490D0, &
  0.0150D0,-0.1220D0,0.0960D0,-0.4000D0,-0.4200D0,-0.4000D0,0.0000D0,-0.0980D0, &
  0.0670D0,-0.4300D0,0.6500D0,0.5200D0,0.6330D0,0.7500D0,0.7500D0,0.3500D0, &
  0.4500D0,0.6330D0,0.4500D0,0.3640D0,0.1650D0,0.3290D0,0.2760D0,-0.4000D0, &
  -0.4500D0,-0.4500D0,-0.4570D0,-0.4500D0,-0.4500D0,0.0000D0,0.0000D0,-0.3100D0, &
  0.0230D0,0.0230D0,-0.1000D0,0.1790D0,-0.1990D0,-0.1330D0,-0.3020D0,-0.3490D0, &
  -0.3110D0,0.0220D0,-0.3610D0,-0.3610D0,-0.3500D0,-0.1380D0,0.0020D0,0.0000D0, &
  -0.0530D0,0.0000D0,-0.0540D0,0.0280D0,-0.0895D0,-0.0410D0,-0.3870D0,-0.3870D0, &
  0.0000D0,0.2570D0,0.2560D0,0.3380D0,0.2690D0,0.0000D0,-0.1600D0,-0.1560D0, &
  -0.1516D0,-0.0760D0,-0.0770D0,-0.0770D0,-0.4180D0,-0.0640D0,0.0000D0,0.0040D0, &
  -0.1650D0,-0.1600D0,0.0840D0,0.0830D0,0.0960D0,0.0000D0,-0.5280D0,-0.1770D0, &
  -0.5000D0,-0.1960D0,0.4920D0,0.0000D0,0.0660D0,0.1450D0,0.0400D0,-0.2207D0, &
  0.0690D0,0.0930D0,0.0800D0,0.0790D0,0.0920D0,0.3700D0,0.5673D0,0.5000D0, &
  0.3544D0,0.3510D0,0.2950D0,0.3320D0,0.4000D0,0.2580D0,0.2700D0,-0.4000D0, &
  -0.0750D0,-0.0760D0,0.3080D0,0.3070D0,0.1400D0,-0.1209D0,0.1690D0,0.1930D0, &
  0.2380D0,0.3700D0,-0.0550D0,-0.0560D0,0.0000D0,0.0000D0,0.0000D0,-0.3381D0, &
  -0.4000D0,0.0120D0,-0.3340D0,0.0000D0,-0.2888D0,-0.2272D0,0.0130D0,-0.3330D0, &
  0.0820D0,0.0000D0,0.3070D0,-0.0390D0,0.3760D0,0.0000D0,0.2990D0,-0.0470D0, &
  -0.0958D0,0.4500D0,0.0000D0,0.4000D0,0.0000D0,0.0000D0,-0.3030D0,-0.3500D0, &
  -0.0430D0,-0.4000D0 ]

prop_tab = 0
pbci_tab = 0.0D0
fcadj_tab = 0.0D0
bci_tab = 0.0D0
bci_has = .false.
sym_tab = 'UNKN  '
do k = 1, nprop
    prop_tab(:, prop_id(k)) = prop_dat(:, k)
end do
do k = 1, npbci
    pbci_tab(pbci_id(k)) = pbci_dat(k)
    fcadj_tab(pbci_id(k)) = fcadj_dat(k)
end do
do k = 1, nbci
    bt = bci_bt(k); ti = bci_i(k); tj = bci_j(k)
    if (bt < 0 .or. bt > 1) cycle
    if (ti < 1 .or. ti > 99 .or. tj < 1 .or. tj > 99) cycle
    bci_tab(bt, ti, tj) = -bci_v(k)
    bci_has(bt, ti, tj) = .true.
    if (ti /= tj) then
        bci_tab(bt, tj, ti) = bci_v(k)
        bci_has(bt, tj, ti) = .true.
    end if
end do
sym_tab( 1) = 'CR    '
sym_tab( 2) = 'C=C   '
sym_tab( 3) = 'C=O   '
sym_tab( 4) = 'CSP   '
sym_tab( 5) = 'HC    '
sym_tab( 6) = 'OR    '
sym_tab( 7) = 'O=C   '
sym_tab( 8) = 'NR    '
sym_tab( 9) = 'N=C   '
sym_tab(10) = 'NC=O  '
sym_tab(11) = 'F     '
sym_tab(12) = 'CL    '
sym_tab(13) = 'BR    '
sym_tab(14) = 'I     '
sym_tab(15) = 'S     '
sym_tab(16) = 'S=C   '
sym_tab(17) = 'S=O   '
sym_tab(18) = 'SO2   '
sym_tab(19) = 'SI    '
sym_tab(20) = 'CR4R  '
sym_tab(21) = 'HOR   '
sym_tab(22) = 'CR3R  '
sym_tab(23) = 'HNR   '
sym_tab(24) = 'HOCO  '
sym_tab(25) = 'PO4   '
sym_tab(26) = 'P     '
sym_tab(27) = 'HN=C  '
sym_tab(28) = 'HNCO  '
sym_tab(29) = 'HOCC  '
sym_tab(30) = 'CE4R  '
sym_tab(31) = 'HOH   '
sym_tab(32) = 'O2CM  '
sym_tab(33) = 'HOS   '
sym_tab(34) = 'NR+   '
sym_tab(35) = 'OM    '
sym_tab(36) = 'HNR+  '
sym_tab(37) = 'CB    '
sym_tab(38) = 'NPYD  '
sym_tab(39) = 'NPYL  '
sym_tab(40) = 'NC=C  '
sym_tab(41) = 'CO2M  '
sym_tab(42) = 'NSP   '
sym_tab(43) = 'NSO2  '
sym_tab(44) = 'STHI  '
sym_tab(45) = 'NO2   '
sym_tab(46) = 'N=O   '
sym_tab(47) = 'NAZT  '
sym_tab(48) = 'NSO   '
sym_tab(49) = 'O+    '
sym_tab(50) = 'HO+   '
sym_tab(51) = 'O=+   '
sym_tab(52) = 'HO=+  '
sym_tab(53) = '=N=   '
sym_tab(54) = 'N+=C  '
sym_tab(55) = 'NCN+  '
sym_tab(56) = 'NGD+  '
sym_tab(57) = 'CGD+  '
sym_tab(58) = 'NPD+  '
sym_tab(59) = 'OFUR  '
sym_tab(60) = 'C%    '
sym_tab(61) = 'NR%   '
sym_tab(62) = 'NM    '
sym_tab(63) = 'C5A   '
sym_tab(64) = 'C5B   '
sym_tab(65) = 'N5A   '
sym_tab(66) = 'N5B   '
sym_tab(67) = 'N2OX  '
sym_tab(68) = 'N3OX  '
sym_tab(69) = 'NPOX  '
sym_tab(70) = 'OH2   '
sym_tab(71) = 'HS    '
sym_tab(72) = 'S2CM  '
sym_tab(73) = 'SO2M  '
sym_tab(74) = '=S=O  '
sym_tab(75) = '-P=C  '
sym_tab(76) = 'N5M   '
sym_tab(77) = 'CLO4  '
sym_tab(78) = 'C5    '
sym_tab(79) = 'N5    '
sym_tab(80) = 'CIM+  '
sym_tab(81) = 'NIM+  '
sym_tab(82) = 'N5AX  '
sym_tab(87) = 'FE+2  '
sym_tab(88) = 'FE+3  '
sym_tab(89) = 'F-    '
sym_tab(90) = 'CL-   '
sym_tab(91) = 'BR-   '
sym_tab(92) = 'LI+   '
sym_tab(93) = 'NA+   '
sym_tab(94) = 'K+    '
sym_tab(95) = 'ZN+2  '
sym_tab(96) = 'CA+2  '
sym_tab(97) = 'CU+1  '
sym_tab(98) = 'CU+2  '
sym_tab(99) = 'MG+2  '
end subroutine


!!==============================================================================
!! Core MMFF94 topological engine (Ring perception, MMFF94 aromaticity,
!! atom typing, bond typing, formal-charge sharing, and partial charges).
!! Pure external subroutines (Fortran 2008 compliant) for direct inclusion
!! in Multiwfn's population_geom.f90.
!!==============================================================================

!!---- Canonicalize hypervalent dative bonds (S+-O-, P+-O-, Cl+-O-) to
!!     hypervalent double bonds so dative and hypervalent inputs yield
!!     identical MMFF94 atom types and partial charges.
subroutine mmff94_cleanup_hypervalent(natm,eleidx,nbond,b_i,b_j,b_ord,fchg)
implicit none
integer,intent(in) :: natm,eleidx(natm),nbond,b_i(nbond),b_j(nbond)
integer,intent(inout) :: b_ord(nbond),fchg(natm)
integer :: i,k,u,v,nnb(natm),term_o_idx(8),nterm_o,nconv,max_conv

nnb = 0
do k = 1, nbond
    nnb(b_i(k)) = nnb(b_i(k)) + 1
    nnb(b_j(k)) = nnb(b_j(k)) + 1
end do

do i = 1, natm
    if (fchg(i) <= 0) cycle
    if (eleidx(i) /= 15 .and. eleidx(i) /= 16 .and. eleidx(i) /= 17) cycle
    ! Count single-bonded anionic terminal O or S (or N with fchg<0) attached to i
    nterm_o = 0
    do k = 1, nbond
        if (b_ord(k) /= 1) cycle
        if (b_i(k) == i) then
            v = b_j(k)
        else if (b_j(k) == i) then
            v = b_i(k)
        else
            cycle
        end if
        if ((eleidx(v) == 8 .or. eleidx(v) == 16) .and. nnb(v) == 1 .and. fchg(v) == -1) then
            if (nterm_o < 8) then
                nterm_o = nterm_o + 1
                term_o_idx(nterm_o) = k
            end if
        end if
    end do
    if (nterm_o == 0) cycle
    if (eleidx(i) == 15) then
        max_conv = min(fchg(i), 1)
    else if (eleidx(i) == 16) then
        if (nnb(i) == 3 .or. nnb(i) == 2) then
            max_conv = min(fchg(i), 1)
        else
            max_conv = min(fchg(i), 2)
        end if
    else ! Cl (ClO4-, ClO3-)
        max_conv = min(fchg(i), 3)
    end if
    nconv = min(max_conv, nterm_o)
    do u = 1, nconv
        k = term_o_idx(u)
        v = b_i(k) + b_j(k) - i
        b_ord(k) = 2
        fchg(i) = fchg(i) - 1
        fchg(v) = fchg(v) + 1
    end do
end do
end subroutine


!!---- Build adjacency lists from bond list
subroutine mmff94_build_adj(natm,nbond,b_i,b_j,maxnb,nnb,nb_atm,nb_bnd)
implicit none
integer,intent(in) :: natm,nbond,b_i(nbond),b_j(nbond),maxnb
integer,intent(out) :: nnb(natm),nb_atm(maxnb,natm),nb_bnd(maxnb,natm)
integer :: k,u,v

nnb = 0
nb_atm = 0
nb_bnd = 0
do k = 1, nbond
    u = b_i(k); v = b_j(k)
    if (u < 1 .or. u > natm .or. v < 1 .or. v > natm .or. u == v) cycle
    if (nnb(u) < maxnb) then
        nnb(u) = nnb(u) + 1
        nb_atm(nnb(u), u) = v
        nb_bnd(nnb(u), u) = k
    end if
    if (nnb(v) < maxnb) then
        nnb(v) = nnb(v) + 1
        nb_atm(nnb(v), v) = u
        nb_bnd(nnb(v), v) = k
    end if
end do
end subroutine


!!---- Find Symmetrized SSSR (union of all smallest finite rings per biconnected component)
!!     Uses iterative Tarjan biconnected components + shortest-cycle BFS +
!!     length-layered GF(2) cycle basis (exact Symmetrized SSSR).
!!     Under PBC / cross-cell connectivity, periodic winding cycles (non-zero net
!!     lattice shift or single long-bond cycles) are excluded.
subroutine mmff94_find_rings(natm,nbond,b_i,b_j,b_shift,b_long,maxnb,nnb,nb_atm,nb_bnd, &
                             maxring,maxrlen,nring,ring_len,ring_atms)
implicit none
integer,intent(in) :: natm,nbond,b_i(max(1,nbond)),b_j(max(1,nbond)),b_shift(3,max(1,nbond)),maxnb
logical,intent(in) :: b_long(max(1,nbond))
integer,intent(in) :: nnb(natm),nb_atm(maxnb,natm),nb_bnd(maxnb,natm)
integer,intent(in) :: maxring,maxrlen
integer,intent(out) :: nring,ring_len(maxring),ring_atms(maxrlen,maxring)

! Iterative Tarjan biconnected components (edge-based)
integer,allocatable :: disc(:),low(:),par(:),par_e(:),cur_idx(:),dfs_stk(:)
integer,allocatable :: estk(:),comp_edges(:),comp_verts(:),v_in_comp(:)
integer :: timer,top_dfs,top_e,u,v,w,e,k,i,j,ncomp_e,ncomp_v,cyclomatic
integer :: start_v

nring = 0
ring_len = 0
ring_atms = 0
if (natm < 3 .or. nbond < 3) return

allocate(disc(natm),low(natm),par(natm),par_e(natm),cur_idx(natm),dfs_stk(natm))
allocate(estk(nbond+1),comp_edges(nbond),comp_verts(natm),v_in_comp(natm))
disc = 0; low = 0; par = 0; par_e = 0; cur_idx = 0
timer = 0; top_e = 0; v_in_comp = 0

do start_v = 1, natm
    if (disc(start_v) /= 0 .or. nnb(start_v) < 2) cycle
    top_dfs = 1
    dfs_stk(1) = start_v
    timer = timer + 1
    disc(start_v) = timer
    low(start_v) = timer
    cur_idx(start_v) = 1

    do while (top_dfs > 0)
        u = dfs_stk(top_dfs)
        if (cur_idx(u) <= nnb(u)) then
            k = cur_idx(u)
            cur_idx(u) = k + 1
            v = nb_atm(k, u)
            e = nb_bnd(k, u)
            if (e == par_e(u)) cycle
            if (disc(v) == 0) then
                top_e = top_e + 1
                estk(top_e) = e
                par(v) = u
                par_e(v) = e
                timer = timer + 1
                disc(v) = timer
                low(v) = timer
                cur_idx(v) = 1
                top_dfs = top_dfs + 1
                dfs_stk(top_dfs) = v
            else if (disc(v) < disc(u)) then
                top_e = top_e + 1
                estk(top_e) = e
                if (disc(v) < low(u)) low(u) = disc(v)
            end if
        else
            top_dfs = top_dfs - 1
            if (top_dfs > 0) then
                w = par(u)
                if (low(u) < low(w)) low(w) = low(u)
                if (low(u) >= disc(w)) then
                    ! Pop biconnected component edges up to par_e(u)
                    ncomp_e = 0
                    ncomp_v = 0
                    do while (top_e > 0)
                        e = estk(top_e)
                        top_e = top_e - 1
                        ncomp_e = ncomp_e + 1
                        comp_edges(ncomp_e) = e
                        i = b_i(e); j = b_j(e)
                        if (v_in_comp(i) == 0) then
                            ncomp_v = ncomp_v + 1
                            comp_verts(ncomp_v) = i
                            v_in_comp(i) = ncomp_v
                        end if
                        if (v_in_comp(j) == 0) then
                            ncomp_v = ncomp_v + 1
                            comp_verts(ncomp_v) = j
                            v_in_comp(j) = ncomp_v
                        end if
                        if (e == par_e(u)) exit
                    end do
                    cyclomatic = ncomp_e - ncomp_v + 1
                    if (cyclomatic >= 1 .and. ncomp_v >= 3) then
                        call mmff94_sssr_biconn(ncomp_v,ncomp_e,comp_verts(1:ncomp_v), &
                             comp_edges(1:ncomp_e),b_i,b_j,b_shift,b_long,nbond,natm,v_in_comp, &
                             maxring,maxrlen,nring,ring_len,ring_atms)
                    end if
                    do i = 1, ncomp_v
                        v_in_comp(comp_verts(i)) = 0
                    end do
                end if
            end if
        end if
    end do
end do

deallocate(disc,low,par,par_e,cur_idx,dfs_stk,estk,comp_edges,comp_verts,v_in_comp)
end subroutine


!!---- Check whether an ordered cycle in a biconnected component is a finite
!!     molecular ring (net lattice shift == (0,0,0) and not a single long-bond wrap).
subroutine mmff94_check_finite_cycle(rlen,cyc_v,nv,ne,maxnb_c,deg,adj_v,adj_e, &
                                     eu,edges,nbond,b_shift,b_long,is_finite)
implicit none
integer,intent(in) :: rlen,cyc_v(rlen),nv,ne,maxnb_c,deg(nv),adj_v(maxnb_c,nv),adj_e(maxnb_c,nv)
integer,intent(in) :: eu(ne),edges(ne),nbond,b_shift(3,max(1,nbond))
logical,intent(in) :: b_long(max(1,nbond))
logical,intent(out) :: is_finite

integer :: i,k,u,v,e,ge,n_long,cyc_shift(3)

cyc_shift = 0
n_long = 0
do i = 1, rlen
    u = cyc_v(i)
    if (i == rlen) then
        v = cyc_v(1)
    else
        v = cyc_v(i + 1)
    end if
    e = 0
    do k = 1, deg(u)
        if (adj_v(k, u) == v) then
            e = adj_e(k, u); exit
        end if
    end do
    if (e == 0) then
        is_finite = .false.; return
    end if
    ge = edges(e)
    if (eu(e) == u) then
        cyc_shift(:) = cyc_shift(:) + b_shift(:, ge)
    else
        cyc_shift(:) = cyc_shift(:) - b_shift(:, ge)
    end if
    if (b_long(ge)) n_long = n_long + 1
end do
is_finite = (all(cyc_shift == 0) .and. n_long /= 1)
end subroutine


!!---- Compute Symmetrized SSSR inside a single biconnected component
subroutine mmff94_sssr_biconn(nv,ne,verts,edges,b_i,b_j,b_shift,b_long,nbond,natm,v2loc, &
                              maxring,maxrlen,nring,ring_len,ring_atms)
implicit none
integer,intent(in) :: nv,ne,verts(nv),edges(ne),nbond,natm
integer,intent(in) :: b_i(max(1,nbond)),b_j(max(1,nbond)),b_shift(3,max(1,nbond))
logical,intent(in) :: b_long(max(1,nbond))
integer,intent(in) :: v2loc(natm),maxring,maxrlen
integer,intent(inout) :: nring,ring_len(maxring),ring_atms(maxrlen,maxring)

integer :: cyclomatic,maxnb_c,i,j,k,u,v,w,e,ge,rlen,nwords,maxcand,rlen_cap
integer,allocatable :: deg(:),adj_v(:,:),adj_e(:,:)
integer,allocatable :: eu(:),ev(:),dist(:),q(:),par_v(:),par_e(:)
integer :: ncand,ic,cur_len,rank_b,nadd,piv
integer,allocatable :: clen(:),catms(:,:),order(:),basis_piv(:)
integer(8),allocatable :: cmask(:,:),basis(:,:),work(:),cur_mask(:)
integer,allocatable :: path1(:),path2(:),cyc(:),vis_tmp(:)
logical :: dup,is_pbc_comp,is_finite
integer :: n1,n2,tail,head,idx_c,src,b_skip,sp_cnt
integer,allocatable :: par_cnt(:),par_list(:,:),par_elist(:,:)

cyclomatic = ne - nv + 1
if (cyclomatic <= 0) return

allocate(eu(ne),ev(ne),deg(nv))
deg = 0
is_pbc_comp = .false.
do e = 1, ne
    ge = edges(e)
    eu(e) = v2loc(b_i(ge))
    ev(e) = v2loc(b_j(ge))
    deg(eu(e)) = deg(eu(e)) + 1
    deg(ev(e)) = deg(ev(e)) + 1
    if (any(b_shift(:, ge) /= 0) .or. b_long(ge)) is_pbc_comp = .true.
end do
maxnb_c = max(1, maxval(deg))
allocate(adj_v(maxnb_c,nv),adj_e(maxnb_c,nv))
deg = 0
do e = 1, ne
    u = eu(e); v = ev(e)
    deg(u) = deg(u) + 1; adj_v(deg(u), u) = v; adj_e(deg(u), u) = e
    deg(v) = deg(v) + 1; adj_v(deg(v), v) = u; adj_e(deg(v), v) = e
end do

! Fast path: single simple cycle (most organic rings: benzene, furan, proline, etc.)
if (cyclomatic == 1) then
    if (nv <= maxrlen .and. nring < maxring) then
        allocate(cyc(nv))
        u = 1; w = 0
        do i = 1, nv
            cyc(i) = u
            if (adj_v(1, u) /= w) then
                v = adj_v(1, u)
            else
                v = adj_v(2, u)
            end if
            w = u; u = v
        end do
        is_finite = .true.
        if (is_pbc_comp) then
            call mmff94_check_finite_cycle(nv,cyc,nv,ne,maxnb_c,deg,adj_v,adj_e, &
                 eu,edges,nbond,b_shift,b_long,is_finite)
        end if
        if (is_finite) then
            nring = nring + 1
            ring_len(nring) = nv
            do i = 1, nv
                ring_atms(i, nring) = verts(cyc(i))
            end do
        end if
        deallocate(cyc)
    end if
    deallocate(eu,ev,deg,adj_v,adj_e)
    return
end if

! Multi-ring biconnected component: collect candidate short finite simple cycles
rlen_cap = maxrlen
if (is_pbc_comp .and. nv > 40) rlen_cap = min(maxrlen, 8)
maxcand = max(4096, 16 * ne)
nwords = (ne + 63) / 64
allocate(clen(maxcand),catms(maxrlen,maxcand),cmask(nwords,maxcand))
allocate(dist(nv),q(nv+2),par_v(nv),par_e(nv),path1(nv+2),path2(nv+2),cyc(maxrlen+2))
allocate(cur_mask(nwords),vis_tmp(nv))
allocate(par_cnt(nv),par_list(maxnb_c,nv),par_elist(maxnb_c,nv))
ncand = 0

! Pass 1: BFS per edge to collect ALL shortest paths (up to 64 per edge)
do b_skip = 1, ne
    src = eu(b_skip)
    w = ev(b_skip)
    dist = -1
    par_cnt = 0
    dist(src) = 0
    head = 1; tail = 1; q(1) = src
    do while (head <= tail)
        u = q(head); head = head + 1
        if (dist(w) >= 0 .and. dist(u) >= dist(w)) cycle
        if (dist(u) >= rlen_cap - 1) cycle
        do k = 1, deg(u)
            e = adj_e(k, u)
            if (e == b_skip) cycle
            v = adj_v(k, u)
            if (dist(v) == -1) then
                dist(v) = dist(u) + 1
                par_cnt(v) = 1
                par_list(1, v) = u
                par_elist(1, v) = e
                tail = tail + 1
                q(tail) = v
            else if (dist(v) == dist(u) + 1) then
                if (par_cnt(v) < maxnb_c) then
                    par_cnt(v) = par_cnt(v) + 1
                    par_list(par_cnt(v), v) = u
                    par_elist(par_cnt(v), v) = e
                end if
            end if
        end do
    end do
    if (dist(w) < 2) cycle
    rlen = dist(w) + 1
    if (rlen > rlen_cap) cycle
    ! Enumerate all shortest paths from w back to src (capped at 64 per edge)
    sp_cnt = 0
    call mmff94_enum_short_paths(w, src, rlen, b_skip, nv, ne, maxnb_c, deg, adj_v, adj_e, &
         eu, edges, nbond, b_shift, b_long, is_pbc_comp, par_cnt, par_list, par_elist, &
         nwords, maxcand, maxrlen, ncand, clen, catms, cmask, sp_cnt)
end do

! Pass 2: Horton BFS from every vertex (guarantees spanning full cycle space)
do src = 1, nv
    if (ncand >= maxcand) exit
    dist = -1; par_v = 0; par_e = 0
    dist(src) = 0
    head = 1; tail = 1; q(1) = src
    do while (head <= tail)
        u = q(head); head = head + 1
        if (dist(u) >= rlen_cap - 1) cycle
        do k = 1, deg(u)
            v = adj_v(k, u)
            e = adj_e(k, u)
            if (dist(v) == -1) then
                dist(v) = dist(u) + 1
                par_v(v) = u
                par_e(v) = e
                tail = tail + 1
                q(tail) = v
            end if
        end do
    end do
    do e = 1, ne
        u = eu(e); v = ev(e)
        if (par_e(u) == e .or. par_e(v) == e) cycle
        if (dist(u) < 0 .or. dist(v) < 0) cycle
        rlen = dist(u) + dist(v) + 1
        if (rlen < 3 .or. rlen > rlen_cap) cycle
        ! Check vertex-disjoint shortest paths from u and v to src
        n1 = 0; i = u
        do while (i /= 0)
            n1 = n1 + 1; path1(n1) = i; i = par_v(i)
        end do
        n2 = 0; i = v
        do while (i /= 0)
            n2 = n2 + 1; path2(n2) = i; i = par_v(i)
        end do
        if (path1(n1) /= src .or. path2(n2) /= src) cycle
        vis_tmp = 0
        do i = 1, n1 - 1
            vis_tmp(path1(i)) = 1
        end do
        dup = .false.
        do i = 1, n2 - 1
            if (vis_tmp(path2(i)) /= 0) then
                dup = .true.; exit
            end if
        end do
        if (dup) cycle
        idx_c = 0
        do i = 1, n1
            idx_c = idx_c + 1
            cyc(idx_c) = path1(i)
        end do
        do i = n2 - 1, 1, -1
            idx_c = idx_c + 1
            cyc(idx_c) = path2(i)
        end do
        if (is_pbc_comp) then
            call mmff94_check_finite_cycle(rlen,cyc(1:rlen),nv,ne,maxnb_c,deg,adj_v,adj_e, &
                 eu,edges,nbond,b_shift,b_long,is_finite)
            if (.not. is_finite) cycle
        end if
        ! Build cycle mask
        cur_mask = 0_8
        call mmff94_setbit(cur_mask, e)
        i = u
        do while (par_v(i) /= 0)
            call mmff94_setbit(cur_mask, par_e(i))
            i = par_v(i)
        end do
        i = v
        do while (par_v(i) /= 0)
            call mmff94_setbit(cur_mask, par_e(i))
            i = par_v(i)
        end do
        ! Check duplicate against existing candidates
        dup = .false.
        do ic = 1, ncand
            if (clen(ic) /= rlen) cycle
            if (all(cmask(:, ic) == cur_mask(:))) then
                dup = .true.; exit
            end if
        end do
        if (.not. dup .and. ncand < maxcand) then
            ncand = ncand + 1
            clen(ncand) = rlen
            cmask(:, ncand) = cur_mask(:)
            do i = 1, rlen
                catms(i, ncand) = cyc(i)
            end do
        end if
    end do
end do

! Sort candidates by cycle length ascending (insertion sort)
allocate(order(max(1,ncand)))
do i = 1, ncand
    order(i) = i
end do
do i = 2, ncand
    k = order(i)
    j = i - 1
    do while (j >= 1)
        if (clen(order(j)) <= clen(k)) exit
        order(j + 1) = order(j)
        j = j - 1
    end do
    order(j + 1) = k
end do

! Length-layered GF(2) cycle basis (exact Symmetrized SSSR / Relevant Cycles)
allocate(basis(nwords, cyclomatic), basis_piv(cyclomatic), work(nwords))
basis = 0_8; basis_piv = 0; rank_b = 0

i = 1
do while (i <= ncand .and. rank_b < cyclomatic)
    cur_len = clen(order(i))
    ! Find end of length layer cur_len
    j = i
    do while (j < ncand)
        if (clen(order(j + 1)) /= cur_len) exit
        j = j + 1
    end do
    ! Phase A: test every cycle in this layer against strictly shorter basis (< cur_len)
    nadd = 0
    do ic = i, j
        idx_c = order(ic)
        work(:) = cmask(:, idx_c)
        call mmff94_gf2_reduce(nwords, rank_b, basis, basis_piv, work, piv)
        if (piv > 0) then
            ! Linearly independent of all strictly shorter cycles -> belongs to Symmetrized SSSR!
            if (nring < maxring) then
                nring = nring + 1
                ring_len(nring) = cur_len
                do k = 1, cur_len
                    ring_atms(k, nring) = verts(catms(k, idx_c))
                end do
            end if
            nadd = nadd + 1
        end if
    end do
    ! Phase B: insert all independent cycles from this layer into the GF(2) basis
    if (nadd > 0) then
        do ic = i, j
            if (rank_b >= cyclomatic) exit
            idx_c = order(ic)
            work(:) = cmask(:, idx_c)
            call mmff94_gf2_reduce(nwords, rank_b, basis, basis_piv, work, piv)
            if (piv > 0) then
                rank_b = rank_b + 1
                basis(:, rank_b) = work(:)
                basis_piv(rank_b) = piv
            end if
        end do
    end if
    i = j + 1
end do

deallocate(eu,ev,deg,adj_v,adj_e,clen,catms,cmask,dist,q,par_v,par_e)
deallocate(path1,path2,cyc,cur_mask,vis_tmp,par_cnt,par_list,par_elist)
deallocate(order,basis,basis_piv,work)
end subroutine


!!---- Enumerate all shortest paths from target back to src to form finite candidate cycles
subroutine mmff94_enum_short_paths(tgt,src,rlen,b_skip,nv,ne,maxnb_c,deg,adj_v,adj_e, &
           eu,edges,nbond,b_shift,b_long,is_pbc_comp,par_cnt,par_list,par_elist, &
           nwords,maxcand,maxrlen,ncand,clen,catms,cmask,sp_cnt)
implicit none
integer,intent(in) :: tgt,src,rlen,b_skip,nv,ne,maxnb_c,deg(nv),adj_v(maxnb_c,nv),adj_e(maxnb_c,nv)
integer,intent(in) :: eu(ne),edges(ne),nbond,b_shift(3,max(1,nbond))
logical,intent(in) :: b_long(max(1,nbond)),is_pbc_comp
integer,intent(in) :: par_cnt(nv),par_list(maxnb_c,nv),par_elist(maxnb_c,nv)
integer,intent(in) :: nwords,maxcand,maxrlen
integer,intent(inout) :: ncand,clen(maxcand),catms(maxrlen,maxcand),sp_cnt
integer(8),intent(inout) :: cmask(nwords,maxcand)

integer :: depth,stk_v(maxrlen+2),stk_k(maxrlen+2),stk_e(maxrlen+2)
integer :: u,k,ic,i
integer(8) :: cur_mask(nwords)
logical :: dup,is_finite

depth = 1
stk_v(1) = tgt
stk_k(1) = 1
stk_e(1) = 0

do while (depth >= 1)
    if (sp_cnt >= 64 .or. ncand >= maxcand) exit
    u = stk_v(depth)
    if (u == src) then
        sp_cnt = sp_cnt + 1
        is_finite = .true.
        if (is_pbc_comp) then
            call mmff94_check_finite_cycle(rlen,stk_v(1:rlen),nv,ne,maxnb_c,deg,adj_v,adj_e, &
                 eu,edges,nbond,b_shift,b_long,is_finite)
        end if
        if (is_finite) then
            cur_mask = 0_8
            call mmff94_setbit(cur_mask, b_skip)
            do i = 2, depth
                call mmff94_setbit(cur_mask, stk_e(i))
            end do
            dup = .false.
            do ic = 1, ncand
                if (clen(ic) /= rlen) cycle
                if (all(cmask(:, ic) == cur_mask(:))) then
                    dup = .true.; exit
                end if
            end do
            if (.not. dup .and. ncand < maxcand) then
                ncand = ncand + 1
                clen(ncand) = rlen
                cmask(:, ncand) = cur_mask(:)
                do i = 1, rlen
                    catms(i, ncand) = stk_v(i)
                end do
            end if
        end if
        depth = depth - 1
    else if (stk_k(depth) <= par_cnt(u) .and. depth < rlen) then
        k = stk_k(depth)
        stk_k(depth) = k + 1
        depth = depth + 1
        stk_v(depth) = par_list(k, u)
        stk_e(depth) = par_elist(k, u)
        stk_k(depth) = 1
    else
        depth = depth - 1
    end if
end do
end subroutine


subroutine mmff94_setbit(mask,bitidx)
implicit none
integer(8),intent(inout) :: mask(*)
integer,intent(in) :: bitidx
integer :: w,b
w = (bitidx - 1) / 64 + 1
b = mod(bitidx - 1, 64)
mask(w) = ibset(mask(w), b)
end subroutine


subroutine mmff94_gf2_reduce(nwords,rank_b,basis,basis_piv,work,piv)
implicit none
integer,intent(in) :: nwords,rank_b,basis_piv(*)
integer(8),intent(in) :: basis(nwords,*)
integer(8),intent(inout) :: work(nwords)
integer,intent(out) :: piv
integer :: r,w,b,pw,pb

do r = 1, rank_b
    piv = basis_piv(r)
    pw = (piv - 1) / 64 + 1
    pb = mod(piv - 1, 64)
    if (btest(work(pw), pb)) then
        work(1:nwords) = ieor(work(1:nwords), basis(1:nwords, r))
    end if
end do

piv = 0
do w = 1, nwords
    if (work(w) /= 0_8) then
        do b = 0, 63
            if (btest(work(w), b)) then
                piv = (w - 1) * 64 + b + 1
                return
            end if
        end do
    end if
end do
end subroutine


!!---- MMFF94 Aromaticity perception (exact Halgren / RDKit setMMFFAromaticity)
subroutine mmff94_set_aromaticity(natm,eleidx,nbond,b_i,b_j,bo_kek,fchg, &
           maxnb,nnb,nb_atm,nb_bnd,nring,ring_len,ring_atms,maxrlen, &
           atm_arom,bnd_arom,ring_arom)
implicit none
integer,intent(in) :: natm,eleidx(natm),nbond,b_i(nbond),b_j(nbond)
integer,intent(in) :: bo_kek(nbond),fchg(natm),maxnb
integer,intent(in) :: nnb(natm),nb_atm(maxnb,natm),nb_bnd(maxnb,natm)
integer,intent(in) :: nring,maxrlen,ring_len(nring),ring_atms(maxrlen,nring)
logical,intent(out) :: atm_arom(natm),bnd_arom(nbond),ring_arom(nring)

integer :: i,j,k,u,v,e,nxt,nset,old_nset,pi_e,tbo(natm),hyb(natm)
integer :: val_e,lp,norbs,rlen
logical :: in_any_ring(natm),arom_seen(natm),has_mult(natm)
logical :: all_set,move_next,has_nos,exo_dbl,can_arom,in_this_ring
logical :: is_conj_atm

atm_arom = .false.
bnd_arom = .false.
ring_arom = .false.
if (nring <= 0) return

in_any_ring = .false.
do i = 1, nring
    do j = 1, ring_len(i)
        in_any_ring(ring_atms(j, i)) = .true.
    end do
end do

! Compute total Kekule bond order and RDKit-equivalent hybridization (2=SP,3=SP2,4=SP3)
tbo = 0
has_mult = .false.
do e = 1, nbond
    tbo(b_i(e)) = tbo(b_i(e)) + bo_kek(e)
    tbo(b_j(e)) = tbo(b_j(e)) + bo_kek(e)
    if (bo_kek(e) >= 2) then
        has_mult(b_i(e)) = .true.
        has_mult(b_j(e)) = .true.
    end if
end do

hyb = 4
do i = 1, natm
    if (eleidx(i) == 6) then
        val_e = 4
    else if (eleidx(i) == 7) then
        val_e = 5
    else if (eleidx(i) == 8) then
        val_e = 6
    else if (eleidx(i) == 15) then
        val_e = 5
    else if (eleidx(i) == 16) then
        val_e = 6
    else
        hyb(i) = 4
        cycle
    end if
    lp = max(0, (val_e - fchg(i) - tbo(i)) / 2)
    norbs = nnb(i) + lp
    if (norbs <= 2) then
        hyb(i) = 2
    else if (norbs == 3) then
        hyb(i) = 3
    else if (norbs == 4) then
        is_conj_atm = .false.
        if (nnb(i) <= 3) then
            do k = 1, nnb(i)
                v = nb_atm(k, i)
                if (has_mult(v)) then
                    is_conj_atm = .true.; exit
                end if
            end do
        end if
        if (is_conj_atm) then
            hyb(i) = 3
        else
            hyb(i) = 4
        end if
    else
        hyb(i) = 5
    end if
end do

arom_seen = .false.
all_set = .false.
nset = 0
old_nset = -1

do while ((.not. all_set) .and. nset > old_nset)
    do i = 1, nring
        rlen = ring_len(i)
        pi_e = 0
        move_next = .false.
        has_nos = .false.
        exo_dbl = .false.

        do j = 1, rlen
            if (move_next) exit
            u = ring_atms(j, i)
            if (eleidx(u) == 7 .or. eleidx(u) == 8 .or. &
                (eleidx(u) == 16 .and. nnb(u) == 2)) then
                has_nos = .true.
            end if
            if (j == rlen) then
                nxt = ring_atms(1, i)
            else
                nxt = ring_atms(j + 1, i)
            end if
            ! Find bond between u and nxt
            e = 0
            do k = 1, nnb(u)
                if (nb_atm(k, u) == nxt) then
                    e = nb_bnd(k, u); exit
                end if
            end do
            is_conj_atm = .false.
            if (e > 0) is_conj_atm = (bo_kek(e) == 2)
            if (is_conj_atm) then
                pi_e = pi_e + 2
            else
                if (eleidx(u) == 6 .or. (eleidx(u) == 7 .and. tbo(u) == 4)) then
                    do k = 1, nnb(u)
                        v = nb_atm(k, u)
                        ! Check if v is inside ring i
                        in_this_ring = .false.
                        do e = 1, rlen
                            if (ring_atms(e, i) == v) then
                                in_this_ring = .true.; exit
                            end if
                        end do
                        if (in_this_ring) cycle
                        e = nb_bnd(k, u)
                        if (bo_kek(e) == 1) cycle
                        if (in_any_ring(v) .and. (.not. arom_seen(v))) then
                            move_next = .true.; exit
                        end if
                        if (bo_kek(e) == 2) then
                            if (atm_arom(v)) then
                                pi_e = pi_e + 1
                            else
                                exo_dbl = .true.
                            end if
                        end if
                    end do
                end if
            end if
        end do

        if (move_next) cycle

        can_arom = .true.
        do j = 1, rlen
            u = ring_atms(j, i)
            arom_seen(u) = .true.
            if ((eleidx(u) == 6 .or. eleidx(u) == 7) .and. hyb(u) /= 3) then
                can_arom = .false.
            end if
        end do
        if (.not. can_arom) cycle

        if (has_nos .and. (.not. exo_dbl) .and. (mod(rlen, 2) == 1)) then
            pi_e = pi_e + 2
        end if

        if (pi_e > 2 .and. mod(pi_e - 2, 4) == 0) then
            ring_arom(i) = .true.
            do j = 1, rlen
                atm_arom(ring_atms(j, i)) = .true.
            end do
        end if
    end do

    old_nset = nset
    nset = 0
    all_set = .true.
    do i = 1, nring
        do j = 1, ring_len(i)
            if (arom_seen(ring_atms(j, i))) then
                nset = nset + 1
            else
                all_set = .false.
            end if
        end do
    end do
end do

do i = 1, nring
    if (.not. ring_arom(i)) cycle
    rlen = ring_len(i)
    do j = 1, rlen
        u = ring_atms(j, i)
        if (j == rlen) then
            nxt = ring_atms(1, i)
        else
            nxt = ring_atms(j + 1, i)
        end if
        do k = 1, nnb(u)
            if (nb_atm(k, u) == nxt) then
                bnd_arom(nb_bnd(k, u)) = .true.
                exit
            end if
        end do
    end do
end do
end subroutine


!!---- Helper queries for MMFF94 typing
logical function mmff94_is_noxide(u,natm,eleidx,maxnb,nnb,nb_atm)
implicit none
integer,intent(in) :: u,natm,eleidx(natm),maxnb,nnb(natm),nb_atm(maxnb,natm)
integer :: k,v
mmff94_is_noxide = .false.
if (eleidx(u) == 7 .and. nnb(u) >= 3) then
    do k = 1, nnb(u)
        v = nb_atm(k, u)
        if (eleidx(v) == 8 .and. nnb(v) == 1) then
            mmff94_is_noxide = .true.
            return
        end if
    end do
end if
end function


logical function mmff94_in_ring_size(u,rsz,nring,ring_len,ring_atms,maxrlen)
implicit none
integer,intent(in) :: u,rsz,nring,maxrlen,ring_len(nring),ring_atms(maxrlen,nring)
integer :: i,j
mmff94_in_ring_size = .false.
do i = 1, nring
    if (ring_len(i) /= rsz) cycle
    do j = 1, rsz
        if (ring_atms(j, i) == u) then
            mmff94_in_ring_size = .true.
            return
        end if
    end do
end do
end function


logical function mmff94_in_arom_ring_size(u,rsz,nring,ring_len,ring_atms,ring_arom,maxrlen)
implicit none
integer,intent(in) :: u,rsz,nring,maxrlen,ring_len(nring),ring_atms(maxrlen,nring)
logical,intent(in) :: ring_arom(nring)
integer :: i,j
mmff94_in_arom_ring_size = .false.
do i = 1, nring
    if ((.not. ring_arom(i)) .or. ring_len(i) /= rsz) cycle
    do j = 1, rsz
        if (ring_atms(j, i) == u) then
            mmff94_in_arom_ring_size = .true.
            return
        end if
    end do
end do
end function


logical function mmff94_same_ring_size(u,v,rsz,nring,ring_len,ring_atms,maxrlen)
implicit none
integer,intent(in) :: u,v,rsz,nring,maxrlen,ring_len(nring),ring_atms(maxrlen,nring)
integer :: i,j
logical :: has_u,has_v
mmff94_same_ring_size = .false.
do i = 1, nring
    if (ring_len(i) /= rsz) cycle
    has_u = .false.; has_v = .false.
    do j = 1, rsz
        if (ring_atms(j, i) == u) has_u = .true.
        if (ring_atms(j, i) == v) has_v = .true.
    end do
    if (has_u .and. has_v) then
        mmff94_same_ring_size = .true.
        return
    end if
end do
end function


integer function mmff94_num_rings_atm(u,nring,ring_len,ring_atms,maxrlen)
implicit none
integer,intent(in) :: u,nring,maxrlen,ring_len(nring),ring_atms(maxrlen,nring)
integer :: i,j
mmff94_num_rings_atm = 0
do i = 1, nring
    do j = 1, ring_len(i)
        if (ring_atms(j, i) == u) then
            mmff94_num_rings_atm = mmff94_num_rings_atm + 1
            exit
        end if
    end do
end do
end function


!!---- Assign MMFF94 numeric atom types (1..99) for all heavy atoms and hydrogens
!!     Exact port of Halgren/RDKit setMMFFHeavyAtomType + setMMFFHydrogenType.
subroutine mmff94_assign_types(natm,eleidx,nbond,b_i,b_j,bo_kek,fchg, &
           maxnb,nnb,nb_atm,nb_bnd,nring,ring_len,ring_atms,maxrlen, &
           atm_arom,bnd_arom,ring_arom,mmff_type,ierr)
implicit none
integer,intent(in) :: natm,eleidx(natm),nbond,b_i(nbond),b_j(nbond)
integer,intent(in) :: bo_kek(nbond),fchg(natm),maxnb
integer,intent(in) :: nnb(natm),nb_atm(maxnb,natm),nb_bnd(maxnb,natm)
integer,intent(in) :: nring,maxrlen,ring_len(nring),ring_atms(maxrlen,nring)
logical,intent(in) :: atm_arom(natm),bnd_arom(nbond),ring_arom(nring)
integer,intent(out) :: mmff_type(natm),ierr

logical,external :: mmff94_is_noxide,mmff94_in_ring_size,mmff94_in_arom_ring_size,mmff94_same_ring_size
integer,external :: mmff94_num_rings_atm

integer :: bo_eff(nbond),tbo(natm)
integer :: i,j,k,k2,k3,u,v,v2,v3,e,e2,at,z
integer :: nalpha,nbeta,alpha_het(16),beta_het(16)
logical :: alpha_beta_same,is_alpha_os,is_beta_os,is_nso2_or_ncn
logical :: surr_benz,surr_arom,dbl_cn,is_nco_ncs,is_ncn_p,is_ngd_p,is_nnn_nnc
logical :: is_nbr_c,is_nbr_benz,is_isonit,is_nitroso,is_imine_azo,is_nso,is_nsp,is_nazt
logical :: is_ox_h,is_carbox_o,is_carb_o,is_ox_c,is_nitroso_o,is_ox_n,is_nox_o
logical :: is_nitro_o,is_thiosulf_o,is_sulfate_o,is_sulfox_o,is_p_cl_o
logical :: is_cdbl_s,is_odbl_s,is_hocc,is_hoco,is_hop,is_hos
integer :: nN,nfc,n_ar5,n_ar6,nN2,nN3,nO,nS,dbl_el,nTermO_N,nO_SP,nO_N3
integer :: el_dbl_c,el_trp_c,nN2_c,nN3_c,nO_c,nS_c,nN_n,nO_n,nS_n,nTermO_S
integer :: nH_O,nN_cns,nO_cns,nS_cns,nON_S,nS_S,nTermS_nbr,nO_Cl

mmff_type = 0
ierr = 0

tbo = 0
do e = 1, nbond
    tbo(b_i(e)) = tbo(b_i(e)) + bo_kek(e)
    tbo(b_j(e)) = tbo(b_j(e)) + bo_kek(e)
    if (bnd_arom(e)) then
        bo_eff(e) = 4
    else
        bo_eff(e) = bo_kek(e)
    end if
end do

! Pass 1: Heavy atoms
do u = 1, natm
    z = eleidx(u)
    if (z == 1) cycle
    at = 0

    if (atm_arom(u)) then
        if (mmff94_in_arom_ring_size(u,5,nring,ring_len,ring_atms,ring_arom,maxrlen)) then
            nalpha = 0; nbeta = 0
            is_alpha_os = .false.; is_beta_os = .false.; alpha_beta_same = .false.
            if (z == 6 .or. z == 7) then
                do k = 1, nnb(u)
                    v = nb_atm(k, u)
                    if (.not. mmff94_in_arom_ring_size(v,5,nring,ring_len,ring_atms,ring_arom,maxrlen)) cycle
                    if (mmff94_same_ring_size(u,v,5,nring,ring_len,ring_atms,maxrlen)) then
                        if (eleidx(v) == 8 .or. eleidx(v) == 16 .or. &
                            (eleidx(v) == 7 .and. nnb(v) == 3 .and. &
                            (.not. mmff94_is_noxide(v,natm,eleidx,maxnb,nnb,nb_atm)))) then
                            if (nalpha < 16) then
                                nalpha = nalpha + 1
                                alpha_het(nalpha) = v
                            end if
                        end if
                    end if
                    do k2 = 1, nnb(v)
                        v2 = nb_atm(k2, v)
                        if (v2 == u) cycle
                        if (.not. mmff94_in_arom_ring_size(v2,5,nring,ring_len,ring_atms,ring_arom,maxrlen)) cycle
                        if (mmff94_same_ring_size(u,v2,5,nring,ring_len,ring_atms,maxrlen)) then
                            if (eleidx(v2) == 8 .or. eleidx(v2) == 16 .or. &
                                (eleidx(v2) == 7 .and. nnb(v2) == 3 .and. &
                                (.not. mmff94_is_noxide(v2,natm,eleidx,maxnb,nnb,nb_atm)))) then
                                if (nbeta < 16) then
                                    nbeta = nbeta + 1
                                    beta_het(nbeta) = v2
                                end if
                            end if
                        end if
                    end do
                end do
                do i = 1, nalpha
                    if (eleidx(alpha_het(i)) == 8 .or. eleidx(alpha_het(i)) == 16) is_alpha_os = .true.
                end do
                do i = 1, nbeta
                    if (eleidx(beta_het(i)) == 8 .or. eleidx(beta_het(i)) == 16) is_beta_os = .true.
                end do
                if (nalpha > 0 .and. nbeta > 0) then
                    do i = 1, nalpha
                        do j = 1, nbeta
                            if (mmff94_same_ring_size(alpha_het(i),beta_het(j),5, &
                                nring,ring_len,ring_atms,maxrlen)) then
                                alpha_beta_same = .true.
                            end if
                        end do
                    end do
                end if
            end if

            if (z == 6) then
                if (nbeta == 0) then
                    nN = 0; nfc = 0; n_ar5 = 0; n_ar6 = 0
                    do k = 1, nnb(u)
                        v = nb_atm(k, u)
                        if (eleidx(v) == 7 .and. nnb(v) == 3) then
                            nN = nN + 1
                            if (fchg(v) > 0 .and. (.not. mmff94_is_noxide(v,natm,eleidx,maxnb,nnb,nb_atm))) nfc = nfc + 1
                            if (mmff94_in_arom_ring_size(v,5,nring,ring_len,ring_atms,ring_arom,maxrlen)) n_ar5 = n_ar5 + 1
                            if (mmff94_in_arom_ring_size(v,6,nring,ring_len,ring_atms,ring_arom,maxrlen)) n_ar6 = n_ar6 + 1
                        end if
                    end do
                    if ((((nN == 2 .and. n_ar5 > 0) .or. (nN == 3 .and. n_ar5 == 2)) .and. &
                         nfc > 0 .and. n_ar6 == 0)) then
                        at = 80
                    end if
                end if
                if (at == 0 .and. nalpha == nbeta) then
                    surr_benz = .true.; surr_arom = .true.
                    do k = 1, nnb(u)
                        v = nb_atm(k, u)
                        if (eleidx(v) /= 6 .or. (.not. mmff94_in_ring_size(v,6,nring,ring_len,ring_atms,maxrlen))) then
                            surr_benz = .false.
                        end if
                        if (mmff94_same_ring_size(u,v,5,nring,ring_len,ring_atms,maxrlen) .and. &
                            (.not. atm_arom(v))) then
                            surr_arom = .false.
                        end if
                    end do
                    if ((nalpha == 0 .and. nbeta == 0 .and. (.not. surr_benz) .and. surr_arom) .or. &
                        (nalpha > 0 .and. nbeta > 0 .and. ((.not. alpha_beta_same) .or. &
                         ((.not. is_alpha_os) .and. (.not. is_beta_os))))) then
                        at = 78
                    end if
                end if
                if (at == 0 .and. nalpha > 0 .and. (nbeta == 0 .or. is_alpha_os)) at = 63
                if (at == 0 .and. nbeta > 0 .and. (nalpha == 0 .or. is_beta_os)) at = 64
            else if (z == 7) then
                if (mmff94_is_noxide(u,natm,eleidx,maxnb,nnb,nb_atm)) then
                    at = 82
                else if (nalpha == 0 .and. nbeta == 0) then
                    if (nnb(u) == 3) then
                        at = 39
                    else
                        at = 76
                    end if
                else if (nnb(u) == 3 .and. nalpha /= nbeta) then
                    at = 81
                else if (nalpha > 0 .and. (nbeta == 0 .or. is_alpha_os)) then
                    at = 65
                else if (nbeta > 0 .and. (nalpha == 0 .or. is_beta_os)) then
                    at = 66
                else if (nalpha > 0 .and. nbeta > 0) then
                    at = 79
                end if
            else if (z == 8) then
                at = 59
            else if (z == 16) then
                at = 44
            end if
        end if

        if (at == 0 .and. mmff94_in_arom_ring_size(u,6,nring,ring_len,ring_atms,ring_arom,maxrlen)) then
            if (z == 6) then
                at = 37
            else if (z == 7) then
                if (mmff94_is_noxide(u,natm,eleidx,maxnb,nnb,nb_atm)) then
                    at = 69
                else if (nnb(u) == 3) then
                    at = 58
                else
                    at = 38
                end if
            end if
        end if
    end if

    ! Aliphatic heavy atoms
    if (at == 0) then
        select case (z)
        case (3)
            if (nnb(u) == 0) at = 92
        case (6)
            if (nnb(u) == 4) then
                if (mmff94_in_ring_size(u,3,nring,ring_len,ring_atms,maxrlen)) then
                    at = 22
                else if (mmff94_in_ring_size(u,4,nring,ring_len,ring_atms,maxrlen)) then
                    at = 20
                else
                    at = 1
                end if
            else if (nnb(u) == 3) then
                nN2 = 0; nN3 = 0; nO = 0; nS = 0; dbl_el = 0
                do k = 1, nnb(u)
                    v = nb_atm(k, u); e = nb_bnd(k, u)
                    if (bo_eff(e) == 2) dbl_el = eleidx(v)
                    if (nnb(v) == 1) then
                        if (eleidx(v) == 8) nO = nO + 1
                        if (eleidx(v) == 16) nS = nS + 1
                    else if (eleidx(v) == 7) then
                        if (nnb(v) == 3) then
                            nN3 = nN3 + 1
                        else if (nnb(v) == 2 .and. bo_eff(e) == 2) then
                            nN2 = nN2 + 1
                        end if
                    end if
                end do
                if (nN3 >= 2 .and. nN2 == 0 .and. dbl_el == 7) then
                    at = 57
                else if (nO == 2 .or. nS == 2) then
                    at = 41
                else if (mmff94_in_ring_size(u,4,nring,ring_len,ring_atms,maxrlen) .and. dbl_el == 6) then
                    at = 30
                else if (dbl_el == 7 .or. dbl_el == 8 .or. dbl_el == 15 .or. dbl_el == 16) then
                    at = 3
                else
                    at = 2
                end if
            else if (nnb(u) == 2) then
                at = 4
            else if (nnb(u) == 1) then
                at = 60
            end if

        case (7)
            nTermO_N = 0
            is_nso2_or_ncn = .false.
            do k = 1, nnb(u)
                v = nb_atm(k, u)
                if (eleidx(v) == 8 .and. nnb(v) == 1) nTermO_N = nTermO_N + 1
                if (tbo(u) >= 3 .and. (eleidx(v) == 15 .or. eleidx(v) == 16)) then
                    nO_SP = 0
                    do k2 = 1, nnb(v)
                        v2 = nb_atm(k2, v)
                        if (eleidx(v2) == 8 .and. nnb(v2) == 1) nO_SP = nO_SP + 1
                    end do
                    if (nO_SP >= 2) is_nso2_or_ncn = .true.
                end if
            end do

            if (nnb(u) == 4) then
                if (mmff94_is_noxide(u,natm,eleidx,maxnb,nnb,nb_atm)) then
                    at = 68
                else
                    at = 34
                end if
            else if (nnb(u) == 3) then
                if (tbo(u) >= 4) then
                    dbl_cn = .false.
                    do k = 1, nnb(u)
                        v = nb_atm(k, u); e = nb_bnd(k, u)
                        if (bo_eff(e) == 2) then
                            dbl_cn = (eleidx(v) == 7 .or. eleidx(v) == 6)
                            if (eleidx(v) == 6) then
                                do k2 = 1, nnb(v)
                                    if (.not. dbl_cn) exit
                                    v2 = nb_atm(k2, v)
                                    if (v2 == u) cycle
                                    if (eleidx(v2) == 7 .and. nnb(v2) == 3) dbl_cn = .false.
                                end do
                            end if
                        end if
                    end do
                    if (nTermO_N == 1) then
                        at = 67
                    else if (nTermO_N >= 2) then
                        at = 45
                    else if (dbl_cn) then
                        at = 54
                    end if
                end if
                if (at == 0 .and. tbo(u) >= 3) then
                    is_nco_ncs = .false.; is_ncn_p = .false.; is_ngd_p = .false.
                    is_nnn_nnc = .false.; is_nbr_c = .false.; is_nbr_benz = .false.
                    el_dbl_c = 0; el_trp_c = 0
                    nN2_c = 0; nN3_c = 0; nO_c = 0; nS_c = 0
                    do k = 1, nnb(u)
                        v = nb_atm(k, u)
                        if (eleidx(v) == 6) then
                            is_nbr_c = .true.
                            if (atm_arom(v) .and. mmff94_in_ring_size(v,6,nring,ring_len,ring_atms,maxrlen)) then
                                is_nbr_benz = .true.
                            end if
                            nN2_c = 0; nN3_c = 0; nO_c = 0; nS_c = 0
                            nfc = 0; n_ar6 = 0
                            do k2 = 1, nnb(v)
                                v2 = nb_atm(k2, v); e2 = nb_bnd(k2, v)
                                if (bo_eff(e2) == 2 .and. (eleidx(v2) == 8 .or. eleidx(v2) == 16)) is_nco_ncs = .true.
                                if (bo_eff(e2) == 2 .or. (bo_eff(e2) == 4 .and. &
                                    (eleidx(v2) == 6 .or. (eleidx(v2) == 7 .and. &
                                     mmff94_num_rings_atm(v2,nring,ring_len,ring_atms,maxrlen) == 1)))) then
                                    el_dbl_c = eleidx(v2)
                                end if
                                if (bo_eff(e2) == 3) el_trp_c = eleidx(v2)
                                if (eleidx(v2) == 7 .and. nnb(v2) == 3) then
                                    if (fchg(v2) == 1) nfc = nfc + 1
                                    if (mmff94_in_arom_ring_size(v,6,nring,ring_len,ring_atms,ring_arom,maxrlen)) n_ar6 = n_ar6 + 1
                                    nO_N3 = 0
                                    do k3 = 1, nnb(v2)
                                        if (eleidx(nb_atm(k3, v2)) == 8) nO_N3 = nO_N3 + 1
                                    end do
                                    if (nO_N3 < 2) nN3_c = nN3_c + 1
                                end if
                                if (eleidx(v2) == 7 .and. nnb(v2) == 2 .and. &
                                    (bo_eff(e2) == 2 .or. bo_eff(e2) == 4)) nN2_c = nN2_c + 1
                                if (atm_arom(v2)) then
                                    if (eleidx(v2) == 8) nO_c = nO_c + 1
                                    if (eleidx(v2) == 16) nS_c = nS_c + 1
                                end if
                            end do
                            if (el_dbl_c == 7) then
                                if (nN3_c == 2 .and. nN2_c == 0 .and. nfc > 0 .and. &
                                    n_ar6 == 0 .and. nnb(v) < 4) is_ncn_p = .true.
                                if (nN3_c == 3) is_ngd_p = .true.
                            end if
                        end if
                        if (eleidx(v) == 7) then
                            nN_n = 0; nO_n = 0; nS_n = 0
                            do k2 = 1, nnb(v)
                                v2 = nb_atm(k2, v); e2 = nb_bnd(k2, v)
                                if (bo_eff(e2) == 2) then
                                    if (eleidx(v2) == 6) then
                                        do k3 = 1, nnb(v2)
                                            v3 = nb_atm(k3, v2)
                                            if (v3 == v) cycle
                                            if (eleidx(v3) == 7) nN_n = nN_n + 1
                                            if (eleidx(v3) == 8) nO_n = nO_n + 1
                                            if (eleidx(v3) == 16) nS_n = nS_n + 1
                                        end do
                                        if (nO_n == 0 .and. nS_n == 0 .and. nN_n == 0 .and. (.not. is_nbr_benz)) then
                                            is_nnn_nnc = .true.
                                        end if
                                    end if
                                    if (eleidx(v2) == 7 .and. (.not. is_nbr_benz)) is_nnn_nnc = .true.
                                end if
                            end do
                        end if
                    end do
                    if (is_nbr_c) then
                        if (el_trp_c == 7) is_nso2_or_ncn = .true.
                        if (is_ncn_p) then
                            at = 55
                        else if (is_ngd_p) then
                            at = 56
                        else if ((.not. is_nco_ncs) .and. (.not. is_nso2_or_ncn) .and. &
                                 ((nO_c == 0 .and. nS_c == 0 .and. is_nbr_benz) .or. &
                                  el_dbl_c == 6 .or. el_dbl_c == 7 .or. el_dbl_c == 15 .or. el_trp_c == 6)) then
                            at = 40
                        end if
                    end if
                    if (at == 0 .and. (.not. is_nso2_or_ncn) .and. (is_nco_ncs .or. is_nnn_nnc)) then
                        at = 10
                    end if
                end if
            else if (nnb(u) == 2) then
                if (tbo(u) == 4) then
                    is_isonit = .false.
                    do k = 1, nnb(u)
                        if (bo_eff(nb_bnd(k, u)) == 3) is_isonit = .true.
                    end do
                    if (is_isonit) then
                        at = 61
                    else
                        at = 53
                    end if
                else if (tbo(u) == 3) then
                    is_nitroso = .false.; is_imine_azo = .false.
                    do k = 1, nnb(u)
                        v = nb_atm(k, u); e = nb_bnd(k, u)
                        if (bo_eff(e) == 2) then
                            if (eleidx(v) == 8 .and. nTermO_N == 1) is_nitroso = .true.
                            if (eleidx(v) == 6 .or. eleidx(v) == 7) is_imine_azo = .true.
                        end if
                    end do
                    if (is_nitroso .and. (.not. is_imine_azo)) then
                        at = 46
                    else if (is_imine_azo) then
                        at = 9
                    end if
                end if
                if (at == 0 .and. tbo(u) >= 2) then
                    is_nso = .false.
                    do k = 1, nnb(u)
                        v = nb_atm(k, u)
                        if (eleidx(v) == 16) then
                            nTermO_S = 0
                            do k2 = 1, nnb(v)
                                v2 = nb_atm(k2, v)
                                if (eleidx(v2) == 8 .and. nnb(v2) == 1) nTermO_S = nTermO_S + 1
                            end do
                            if (nTermO_S == 1) is_nso = .true.
                        end if
                    end do
                    if (is_nso) then
                        at = 48
                    else if (.not. is_nso2_or_ncn) then
                        at = 62
                    end if
                end if
            end if

            if (at == 0 .and. is_nso2_or_ncn) then
                at = 43
            else if (at == 0 .and. nnb(u) == 1) then
                is_nsp = .false.; is_nazt = .false.
                v = nb_atm(1, u); e = nb_bnd(1, u)
                if (bo_eff(e) == 3) is_nsp = .true.
                if (eleidx(v) == 7 .and. nnb(v) == 2) then
                    do k2 = 1, nnb(v)
                        v2 = nb_atm(k2, v)
                        if ((eleidx(v2) == 7 .and. nnb(v2) == 2) .or. &
                            (eleidx(v2) == 6 .and. nnb(v2) == 3)) is_nazt = .true.
                    end do
                end if
                if (is_nsp) then
                    at = 42
                else if (is_nazt) then
                    at = 47
                end if
            end if
            if (at == 0) at = 8

        case (8)
            if (nnb(u) == 3) then
                at = 49
            else if (nnb(u) == 2) then
                if (tbo(u) == 3) then
                    at = 51
                else
                    nH_O = 0
                    do k = 1, nnb(u)
                        if (eleidx(nb_atm(k, u)) == 1) nH_O = nH_O + 1
                    end do
                    if (nH_O == 2) then
                        at = 70
                    else
                        at = 6
                    end if
                end if
            else if (nnb(u) <= 1) then
                nN_cns = 0; nO_cns = 0; nS_cns = 0
                is_ox_h = .false.; is_carbox_o = .false.; is_carb_o = .false.
                is_ox_c = .false.; is_nitroso_o = .false.; is_ox_n = .false.
                is_nox_o = .false.; is_nitro_o = .false.; is_thiosulf_o = .false.
                is_sulfate_o = .false.; is_sulfox_o = .false.; is_p_cl_o = .false.
                if (nnb(u) == 1) then
                    v = nb_atm(1, u); e = nb_bnd(1, u)
                    if (eleidx(v) == 6 .or. eleidx(v) == 7 .or. eleidx(v) == 16) then
                        do k2 = 1, nnb(v)
                            v2 = nb_atm(k2, v)
                            if (eleidx(v2) == 7 .and. nnb(v2) == 2) nN_cns = nN_cns + 1
                            if (eleidx(v2) == 8 .and. nnb(v2) == 1) nO_cns = nO_cns + 1
                            if (eleidx(v2) == 16 .and. nnb(v2) == 1) nS_cns = nS_cns + 1
                        end do
                    end if
                    if (eleidx(v) == 1) is_ox_h = .true.
                    if (eleidx(v) == 6) then
                        is_carbox_o = (nO_cns == 2)
                        is_carb_o = (bo_eff(e) == 2)
                        is_ox_c = (bo_eff(e) == 1 .and. nO_cns == 1)
                    end if
                    if (eleidx(v) == 7) then
                        is_nitroso_o = (bo_eff(e) == 2)
                        if (bo_eff(e) == 1 .and. nO_cns == 1) then
                            is_ox_n = (nnb(v) == 2 .or. tbo(v) == 3)
                            is_nox_o = (tbo(v) == 4)
                        end if
                        is_nitro_o = (nO_cns >= 2)
                    end if
                    if (eleidx(v) == 16) then
                        is_thiosulf_o = (nS_cns == 1)
                        is_sulfate_o = (bo_eff(e) == 1 .or. (bo_eff(e) == 2 .and. (nO_cns + nN_cns) > 1))
                        is_sulfox_o = (bo_eff(e) == 2 .and. (nO_cns + nN_cns) == 1)
                    end if
                    is_p_cl_o = (eleidx(v) == 15 .or. eleidx(v) == 17)
                end if
                if (is_ox_c .or. is_ox_n .or. is_ox_h) then
                    at = 35
                else if (is_carbox_o .or. is_nitro_o .or. is_nox_o .or. is_thiosulf_o .or. &
                         is_sulfate_o .or. is_p_cl_o) then
                    at = 32
                else if (is_carb_o .or. is_nitroso_o .or. is_sulfox_o) then
                    at = 7
                end if
            end if

        case (9)
            if (nnb(u) == 1) then
                at = 11
            else if (nnb(u) == 0) then
                at = 89
            end if
        case (11)
            if (nnb(u) == 0) at = 93
        case (12)
            if (nnb(u) == 0) at = 99
        case (14)
            at = 19
        case (15)
            if (nnb(u) == 4) then
                at = 25
            else if (nnb(u) == 3) then
                at = 26
            else if (nnb(u) == 2) then
                at = 75
            end if
        case (16)
            if (nnb(u) == 3 .or. nnb(u) == 4) then
                nON_S = 0; nS_S = 0; is_cdbl_s = .false.
                do k = 1, nnb(u)
                    v = nb_atm(k, u); e = nb_bnd(k, u)
                    if (eleidx(v) == 6 .and. bo_eff(e) == 2) is_cdbl_s = .true.
                    if ((nnb(v) == 1 .and. eleidx(v) == 8) .or. &
                        (nnb(v) == 2 .and. eleidx(v) == 7)) nON_S = nON_S + 1
                    if (nnb(v) == 1 .and. eleidx(v) == 16) nS_S = nS_S + 1
                end do
                if ((nnb(u) == 3 .and. nON_S == 2 .and. is_cdbl_s) .or. nnb(u) == 4) then
                    at = 18
                else if ((nON_S > 0 .and. nS_S > 0) .or. (nON_S == 2 .and. (.not. is_cdbl_s))) then
                    at = 73
                else
                    at = 17
                end if
            else if (nnb(u) == 2) then
                is_odbl_s = .false.
                do k = 1, nnb(u)
                    v = nb_atm(k, u); e = nb_bnd(k, u)
                    if (eleidx(v) == 8 .and. bo_eff(e) == 2) is_odbl_s = .true.
                end do
                if (is_odbl_s) then
                    at = 74
                else
                    at = 15
                end if
            else if (nnb(u) == 1) then
                nTermS_nbr = 0; is_cdbl_s = .false.
                v = nb_atm(1, u); e = nb_bnd(1, u)
                do k2 = 1, nnb(v)
                    v2 = nb_atm(k2, v)
                    if (eleidx(v2) == 16 .and. nnb(v2) == 1) nTermS_nbr = nTermS_nbr + 1
                end do
                if (eleidx(v) == 6 .and. bo_eff(e) == 2) is_cdbl_s = .true.
                if (is_cdbl_s .and. nTermS_nbr /= 2) then
                    at = 16
                else
                    at = 72
                end if
            end if

        case (17)
            if (nnb(u) == 4) then
                nO_Cl = 0
                do k = 1, nnb(u)
                    if (eleidx(nb_atm(k, u)) == 8) nO_Cl = nO_Cl + 1
                end do
                if (nO_Cl == 4) at = 77
            else if (nnb(u) == 1) then
                at = 12
            else if (nnb(u) == 0) then
                at = 90
            end if
        case (19)
            if (nnb(u) == 0) at = 94
        case (20)
            if (nnb(u) == 0) at = 96
        case (26)
            if (nnb(u) == 0) then
                if (fchg(u) == 2) at = 87
                if (fchg(u) == 3) at = 88
            end if
        case (29)
            if (nnb(u) == 0) then
                if (fchg(u) == 1) at = 97
                if (fchg(u) == 2) at = 98
            end if
        case (30)
            if (nnb(u) == 0) at = 95
        case (35)
            if (nnb(u) == 1) then
                at = 13
            else if (nnb(u) == 0) then
                at = 91
            end if
        case (53)
            if (nnb(u) == 1) at = 14
        end select
    end if

    mmff_type(u) = at
    if (at == 0) ierr = 1
end do

! Pass 2: Hydrogens
do u = 1, natm
    if (eleidx(u) /= 1) cycle
    at = 0
    if (nnb(u) >= 1) then
        v = nb_atm(1, u)
        select case (eleidx(v))
        case (6, 14)
            at = 5
        case (7)
            select case (mmff_type(v))
            case (8, 39, 62, 67, 68)
                at = 23
            case (34, 54, 55, 56, 58, 81)
                at = 36
            case (9)
                at = 27
            case default
                at = 28
            end select
        case (8)
            select case (mmff_type(v))
            case (49)
                at = 50
            case (51)
                at = 52
            case (70)
                at = 31
            case (6)
                is_hocc = .false.; is_hoco = .false.; is_hop = .false.; is_hos = .false.
                do k2 = 1, nnb(v)
                    v2 = nb_atm(k2, v)
                    if (eleidx(v2) == 6) then
                        do k3 = 1, nnb(v2)
                            v3 = nb_atm(k3, v2); e2 = nb_bnd(k3, v2)
                            if (v3 == v) cycle
                            if ((eleidx(v3) == 6 .or. eleidx(v3) == 7) .and. &
                                (bo_eff(e2) == 2 .or. bo_eff(e2) == 4)) is_hocc = .true.
                            if (eleidx(v3) == 8 .and. bo_eff(e2) == 2) is_hoco = .true.
                        end do
                    end if
                    if (eleidx(v2) == 15) is_hop = .true.
                    if (eleidx(v2) == 16) is_hos = .true.
                end do
                if (is_hoco .or. is_hop) then
                    at = 24
                else if (is_hocc) then
                    at = 29
                else if (is_hos) then
                    at = 33
                else
                    at = 21
                end if
            case default
                at = 21
            end select
        case (15, 16)
            at = 71
        end select
    end if
    mmff_type(u) = at
    if (at == 0) ierr = 1
end do
end subroutine


!!---- Compute MMFF94 shared formal charges and partial atomic charges
!!     Exact Eq. 15 of Halgren, J. Comput. Chem. 17, 616-641 (1996).
subroutine mmff94_compute_charges(natm,eleidx,nbond,b_i,b_j,bo_kek,fchg, &
           maxnb,nnb,nb_atm,nb_bnd,nring,ring_len,ring_atms,maxrlen, &
           atm_arom,bnd_arom,mmff_type,prop_tab,pbci_tab,fcadj_tab,bci_tab,bci_has, &
           mmff_fchg,qarr,npbci_fb)
implicit none
integer,intent(in) :: natm,eleidx(natm),nbond,b_i(nbond),b_j(nbond)
integer,intent(in) :: bo_kek(nbond),fchg(natm),maxnb
integer,intent(in) :: nnb(natm),nb_atm(maxnb,natm),nb_bnd(maxnb,natm)
integer,intent(in) :: nring,maxrlen,ring_len(nring),ring_atms(maxrlen,nring)
logical,intent(in) :: atm_arom(natm),bnd_arom(nbond)
integer,intent(in) :: mmff_type(natm),prop_tab(8,99)
real*8,intent(in) :: pbci_tab(99),fcadj_tab(99),bci_tab(0:1,99,99)
logical,intent(in) :: bci_has(0:1,99,99)
real*8,intent(out) :: mmff_fchg(natm),qarr(natm)
integer,intent(out) :: npbci_fb

integer :: idx,i,j,k,k2,v,v2,e,at,nat2,bt,nSecN,nTermOS,nN5M,nconj,old_nconj
real*8 :: fc,q0,M_crd,v_adj,sum_fc,sum_bci,nbr_fc
logical :: conj_mark(natm),found_r

mmff_fchg = 0.0D0
qarr = 0.0D0
npbci_fb = 0

! Step 1: MMFF94 formal charges (including delocalized sharing)
do idx = 1, natm
    at = mmff_type(idx)
    fc = 0.0D0
    select case (at)
    case (32, 72)
        do k = 1, nnb(idx)
            v = nb_atm(k, idx)
            nat2 = mmff_type(v)
            nSecN = 0; nTermOS = 0
            do k2 = 1, nnb(v)
                v2 = nb_atm(k2, v)
                if (eleidx(v2) == 7 .and. nnb(v2) == 2 .and. (.not. atm_arom(v2))) nSecN = nSecN + 1
                if ((eleidx(v2) == 8 .or. eleidx(v2) == 16) .and. nnb(v2) == 1) nTermOS = nTermOS + 1
            end do
            if (eleidx(v) == 16 .and. nTermOS == 2 .and. nSecN == 1) nSecN = 0
            if (eleidx(v) == 6 .and. nTermOS > 0) then
                if (nTermOS == 1) then
                    fc = -1.0D0
                else
                    fc = -dble(nTermOS - 1) / dble(nTermOS)
                end if
                exit
            else if (nat2 == 45 .and. nTermOS == 3) then
                fc = -1.0D0 / 3.0D0
                exit
            else if (nat2 == 25 .and. nTermOS > 0) then
                if (nTermOS == 1) then
                    fc = 0.0D0
                else
                    fc = -dble(nTermOS - 1) / dble(nTermOS)
                end if
                exit
            else if (nat2 == 18 .and. nTermOS > 0) then
                if (nSecN + nTermOS == 2) then
                    fc = 0.0D0
                else
                    fc = -dble(nSecN + nTermOS - 2) / dble(nTermOS)
                end if
                exit
            else if (nat2 == 73 .and. nTermOS > 0) then
                if (nTermOS == 1) then
                    fc = 0.0D0
                else
                    fc = -dble(nTermOS - 1) / dble(nTermOS)
                end if
                exit
            else if (nat2 == 77 .and. nTermOS > 0) then
                fc = -1.0D0 / dble(nTermOS)
                exit
            end if
        end do

    case (76)
        found_r = .false.
        do i = 1, nring
            do j = 1, ring_len(i)
                if (ring_atms(j, i) == idx) then
                    found_r = .true.; exit
                end if
            end do
            if (found_r) then
                nN5M = 0
                do j = 1, ring_len(i)
                    if (mmff_type(ring_atms(j, i)) == 76) nN5M = nN5M + 1
                end do
                if (nN5M > 0) fc = -1.0D0 / dble(nN5M)
                exit
            end if
        end do

    case (55, 56, 81)
        fc = dble(fchg(idx))
        nconj = 1; old_nconj = 0
        conj_mark = .false.
        conj_mark(idx) = .true.
        do while (nconj > old_nconj)
            old_nconj = nconj
            do i = 1, natm
                if (.not. conj_mark(i)) cycle
                do k = 1, nnb(i)
                    v = nb_atm(k, i)
                    nat2 = mmff_type(v)
                    if (nat2 /= 57 .and. nat2 /= 80) cycle
                    do k2 = 1, nnb(v)
                        v2 = nb_atm(k2, v)
                        nat2 = mmff_type(v2)
                        if (nat2 /= 55 .and. nat2 /= 56 .and. nat2 /= 81) cycle
                        if (.not. conj_mark(v2)) then
                            conj_mark(v2) = .true.
                            fc = fc + dble(fchg(v2))
                            nconj = nconj + 1
                        end if
                    end do
                end do
            end do
        end do
        if (nconj > 0) fc = fc / dble(nconj)

    case (61)
        do k = 1, nnb(idx)
            v = nb_atm(k, idx)
            if (mmff_type(v) == 42) fc = 1.0D0
        end do

    case (34, 49, 51, 54, 58, 92, 93, 94, 97)
        fc = 1.0D0
    case (87, 95, 96, 98, 99)
        fc = 2.0D0
    case (88)
        fc = 3.0D0
    case (35, 62, 89, 90, 91)
        fc = -1.0D0
    end select
    mmff_fchg(idx) = fc
end do

! Step 2: MMFF94 partial atomic charges (Eq. 15, MMFF.V)
do idx = 1, natm
    at = mmff_type(idx)
    if (at < 1 .or. at > 99) cycle
    q0 = mmff_fchg(idx)
    M_crd = dble(prop_tab(2, at))
    v_adj = fcadj_tab(at)
    sum_fc = 0.0D0
    sum_bci = 0.0D0

    if (abs(v_adj) < 1.0D-12) then
        do k = 1, nnb(idx)
            v = nb_atm(k, idx)
            nbr_fc = mmff_fchg(v)
            if (nbr_fc < 0.0D0 .and. nnb(v) > 0) then
                q0 = q0 + nbr_fc / (2.0D0 * dble(nnb(v)))
            end if
        end do
    end if
    if (at == 62) then
        do k = 1, nnb(idx)
            v = nb_atm(k, idx)
            nbr_fc = mmff_fchg(v)
            if (nbr_fc > 0.0D0) q0 = q0 - nbr_fc / 2.0D0
        end do
    end if

    do k = 1, nnb(idx)
        v = nb_atm(k, idx)
        e = nb_bnd(k, idx)
        nat2 = mmff_type(v)
        if (nat2 < 1 .or. nat2 > 99) cycle
        ! MMFF bond type BT: 1 iff single (non-aromatic) bond & ((sbmb1&sbmb2) or (arom1&arom2))
        if ((.not. bnd_arom(e)) .and. bo_kek(e) == 1 .and. &
            ((prop_tab(8, at) /= 0 .and. prop_tab(8, nat2) /= 0) .or. &
             (prop_tab(6, at) /= 0 .and. prop_tab(6, nat2) /= 0))) then
            bt = 1
        else
            bt = 0
        end if
        if (bci_has(bt, at, nat2)) then
            sum_bci = sum_bci + bci_tab(bt, at, nat2)
        else
            sum_bci = sum_bci + (pbci_tab(at) - pbci_tab(nat2))
            if (idx < v) npbci_fb = npbci_fb + 1
        end if
        sum_fc = sum_fc + mmff_fchg(v)
    end do

    qarr(idx) = (1.0D0 - M_crd * v_adj) * q0 + v_adj * sum_fc + sum_bci
end do
end subroutine


!!==============================================================================
!! 3D Geometry-Only Chemical Perception for MMFF94 (and .mol/.mol2 export)
!! Input:  atomic numbers eleidx(1:natm), 3D coordinates xyz_ang(3,1:natm),
!!         overall net charge chgnet_int
!! Output: covalent bond list (b_i, b_j), Kekule bond orders bo_kek (1/2/3),
!!         formal atomic charges fchg(1:natm), and reliability warning flags.
!! Pure external subroutines (Fortran 2008 compliant).
!!==============================================================================

!!---- Standard covalent radii (Angstrom): Cordero 2008 / Pyykko 2009 single,
!!     plus Pyykko 2009 double (r2) and triple (r3) bond radii for main group.
subroutine mmff94_covrad(z,r1,r2,r3)
implicit none
integer,intent(in) :: z
real*8,intent(out) :: r1,r2,r3
real*8,parameter :: r1_tab(103) = [ &
  0.31D0,0.28D0,1.28D0,0.96D0,0.84D0,0.76D0,0.71D0,0.66D0,0.57D0,0.58D0, & ! 1-10
  1.66D0,1.41D0,1.21D0,1.11D0,1.07D0,1.05D0,1.02D0,1.06D0,2.03D0,1.76D0, & ! 11-20
  1.70D0,1.60D0,1.53D0,1.39D0,1.39D0,1.32D0,1.26D0,1.24D0,1.32D0,1.22D0, & ! 21-30
  1.22D0,1.20D0,1.19D0,1.20D0,1.20D0,1.16D0,2.20D0,1.95D0,1.90D0,1.75D0, & ! 31-40
  1.64D0,1.54D0,1.47D0,1.46D0,1.42D0,1.39D0,1.45D0,1.44D0,1.42D0,1.39D0, & ! 41-50
  1.39D0,1.38D0,1.39D0,1.40D0,2.44D0,2.15D0,2.07D0,2.04D0,2.03D0,2.01D0, & ! 51-60
  1.99D0,1.98D0,1.98D0,1.96D0,1.94D0,1.92D0,1.92D0,1.89D0,1.90D0,1.87D0, & ! 61-70
  1.87D0,1.75D0,1.70D0,1.62D0,1.51D0,1.44D0,1.41D0,1.36D0,1.36D0,1.32D0, & ! 71-80
  1.45D0,1.46D0,1.48D0,1.40D0,1.50D0,1.50D0,2.60D0,2.21D0,2.15D0,2.06D0, & ! 81-90
  2.00D0,1.96D0,1.90D0,1.87D0,1.80D0,1.69D0,1.66D0,1.68D0,1.65D0,1.67D0, & ! 91-100
  1.73D0,1.76D0,1.61D0 ]

if (z >= 1 .and. z <= 103) then
    r1 = r1_tab(z)
else
    r1 = 1.50D0
end if
r2 = r1 - 0.08D0
r3 = r1 - 0.15D0
select case (z)
case (1);  r1 = 0.31D0; r2 = 0.31D0; r3 = 0.31D0
case (5);  r1 = 0.84D0; r2 = 0.78D0; r3 = 0.73D0
case (6);  r1 = 0.75D0; r2 = 0.67D0; r3 = 0.60D0
case (7);  r1 = 0.71D0; r2 = 0.60D0; r3 = 0.54D0
case (8);  r1 = 0.64D0; r2 = 0.57D0; r3 = 0.53D0
case (9);  r1 = 0.60D0; r2 = 0.59D0; r3 = 0.53D0
case (14); r1 = 1.14D0; r2 = 1.07D0; r3 = 1.02D0
case (15); r1 = 1.09D0; r2 = 1.02D0; r3 = 0.94D0
case (16); r1 = 1.04D0; r2 = 0.94D0; r3 = 0.95D0
case (17); r1 = 1.01D0; r2 = 0.95D0; r3 = 0.93D0
case (35); r1 = 1.18D0; r2 = 1.09D0; r3 = 1.05D0
case (53); r1 = 1.37D0; r2 = 1.29D0; r3 = 1.25D0
end select
end subroutine


!!---- Maximum covalent coordination number for organic/main-group elements
integer function mmff94_max_coord(z)
implicit none
integer,intent(in) :: z
select case (z)
case (1);  mmff94_max_coord = 1
case (6);  mmff94_max_coord = 4
case (7);  mmff94_max_coord = 4
case (8);  mmff94_max_coord = 3
case (9);  mmff94_max_coord = 1
case (14); mmff94_max_coord = 4
case (15); mmff94_max_coord = 5
case (16); mmff94_max_coord = 6
case (17); mmff94_max_coord = 4
case (35); mmff94_max_coord = 3
case (53); mmff94_max_coord = 3
case default; mmff94_max_coord = 8
end select
end function


!!---- Check whether an element is an MMFF94 monoatomic metal ion
logical function mmff94_is_metal_ion(z)
implicit none
integer,intent(in) :: z
select case (z)
case (3, 11, 12, 19, 20, 26, 29, 30)
    mmff94_is_metal_ion = .true.
case default
    mmff94_is_metal_ion = .false.
end select
end function


!!---- Compute exact Gram-matrix inverse and perpendicular cell heights for 1D/2D/3D PBC
subroutine mmff94_pbc_metric(pbc_dim,cellv_ang,ginv,cell_h,ok)
implicit none
integer,intent(in) :: pbc_dim
real*8,intent(in) :: cellv_ang(3,3)
real*8,intent(out) :: ginv(3,3),cell_h(3)
logical,intent(out) :: ok

real*8 :: g(3,3),det,c11,c12,c13,c22,c23,c33
integer :: p,q

ginv = 0.0D0
cell_h = 1.0D30
ok = .false.
if (pbc_dim < 1 .or. pbc_dim > 3) return

g = 0.0D0
do p = 1, pbc_dim
    do q = 1, pbc_dim
        g(p, q) = dot_product(cellv_ang(:, p), cellv_ang(:, q))
    end do
end do

if (pbc_dim == 1) then
    det = g(1, 1)
    if (det <= 1.0D-10) return
    ginv(1, 1) = 1.0D0 / det
else if (pbc_dim == 2) then
    det = g(1, 1)*g(2, 2) - g(1, 2)*g(2, 1)
    if (det <= 1.0D-10) return
    ginv(1, 1) =  g(2, 2) / det
    ginv(2, 2) =  g(1, 1) / det
    ginv(1, 2) = -g(1, 2) / det
    ginv(2, 1) = -g(2, 1) / det
else
    c11 = g(2,2)*g(3,3) - g(2,3)*g(3,2)
    c12 = g(2,3)*g(3,1) - g(2,1)*g(3,3)
    c13 = g(2,1)*g(3,2) - g(2,2)*g(3,1)
    c22 = g(1,1)*g(3,3) - g(1,3)*g(3,1)
    c23 = g(1,2)*g(3,1) - g(1,1)*g(3,2)
    c33 = g(1,1)*g(2,2) - g(1,2)*g(2,1)
    det = g(1,1)*c11 + g(1,2)*c12 + g(1,3)*c13
    if (det <= 1.0D-10) return
    ginv(1,1) = c11 / det; ginv(1,2) = c12 / det; ginv(1,3) = c13 / det
    ginv(2,1) = c12 / det; ginv(2,2) = c22 / det; ginv(2,3) = c23 / det
    ginv(3,1) = c13 / det; ginv(3,2) = c23 / det; ginv(3,3) = c33 / det
end if

do p = 1, pbc_dim
    if (ginv(p, p) <= 1.0D-12) return
    cell_h(p) = 1.0D0 / sqrt(ginv(p, p))
end do
ok = .true.
end subroutine


!!---- Perceive 3D covalent connectivity with max-coordination pruning.
!!     Supports 0D molecules, 1D/2D/3D PBC (exact Gram-matrix shift search, including
!!     self-bonds and parallel periodic bonds), and cross-cell connectivity from input
!!     .mol/.mol2 bond tables when cell vectors are unavailable.
subroutine mmff94_perceive_conn_pbc(natm,eleidx,xyz_ang,skip_metal_bonds, &
                                    pbc_dim,cellv_ang,ginv,cell_h, &
                                    use_conn_in,conn_dim,conn_in,maxbond, &
                                    nbond,b_i,b_j,b_shift,b_len,b_long,n_xcell_conn,ierr)
implicit none
integer,intent(in) :: natm,eleidx(natm),pbc_dim,conn_dim,maxbond
real*8,intent(in) :: xyz_ang(3,natm),cellv_ang(3,3),ginv(3,3),cell_h(3)
logical,intent(in) :: skip_metal_bonds,use_conn_in
integer*2,intent(in) :: conn_in(conn_dim,conn_dim)
integer,intent(out) :: nbond,b_i(maxbond),b_j(maxbond),b_shift(3,maxbond),n_xcell_conn,ierr
real*8,intent(out) :: b_len(maxbond)
logical,intent(out) :: b_long(maxbond)

integer,external :: mmff94_max_coord
logical,external :: mmff94_is_metal_ion

integer :: i,j,k,u,v,p,q,worst_k,mc_u,mc_v,n_drop,cval
integer :: s_rad(3),s0(3),s(3),ds1,ds2,ds3
integer,allocatable :: deg(:)
real*8 :: r1(natm),r2(natm),r3(natm),dr0(3),dvec(3),proj(3),f_p
real*8 :: d2,d,rsum,rcut,ratio,worst_rat,d_est
real*8,allocatable :: b_rat(:)
logical,allocatable :: alive(:)
logical :: any_over,already_bonded,canon_pos

nbond = 0
n_xcell_conn = 0
ierr = 0
do i = 1, natm
    call mmff94_covrad(eleidx(i), r1(i), r2(i), r3(i))
end do

allocate(deg(natm), b_rat(maxbond), alive(maxbond))

if (pbc_dim == 0) then
    ! 0D isolated coordinates
    do i = 1, natm - 1
        if (skip_metal_bonds .and. mmff94_is_metal_ion(eleidx(i))) cycle
        do j = i + 1, natm
            if (skip_metal_bonds .and. mmff94_is_metal_ion(eleidx(j))) cycle
            dr0(:) = xyz_ang(:, j) - xyz_ang(:, i)
            d2 = dr0(1)*dr0(1) + dr0(2)*dr0(2) + dr0(3)*dr0(3)
            if (d2 < 0.0625D0) then ! < 0.25 Angstrom overlap
                ierr = 2
                deallocate(deg, b_rat, alive)
                return
            end if
            if (d2 > 16.0D0) cycle
            d = sqrt(d2)
            if (d < 0.40D0) cycle
            rsum = r1(i) + r1(j)
            if (eleidx(i) == 1 .and. eleidx(j) == 1) then
                rcut = 0.90D0
            else if (eleidx(i) == 1 .or. eleidx(j) == 1) then
                rcut = min(1.25D0 * rsum, rsum + 0.32D0)
            else
                rcut = min(1.24D0 * rsum, rsum + 0.40D0)
            end if
            if (d <= rcut) then
                if (nbond >= maxbond) then
                    ierr = 3
                    deallocate(deg, b_rat, alive)
                    return
                end if
                nbond = nbond + 1
                b_i(nbond) = i
                b_j(nbond) = j
                b_shift(:, nbond) = 0
                b_len(nbond) = d
                b_long(nbond) = .false.
                b_rat(nbond) = d / rsum
                alive(nbond) = .true.
            end if
        end do
    end do

    ! Supplement unambiguous cross-cell bonds from input .mol/.mol2 bond table when no cell info is present
    if (use_conn_in .and. conn_dim >= natm) then
        do i = 1, natm - 1
            if (skip_metal_bonds .and. mmff94_is_metal_ion(eleidx(i))) cycle
            do j = i + 1, natm
                if (conn_in(i, j) <= 0_2) cycle
                if (skip_metal_bonds .and. mmff94_is_metal_ion(eleidx(j))) cycle
                already_bonded = .false.
                do k = 1, nbond
                    if (b_i(k) == i .and. b_j(k) == j) then
                        already_bonded = .true.; exit
                    end if
                end do
                if (already_bonded) cycle
                dr0(:) = xyz_ang(:, j) - xyz_ang(:, i)
                d = sqrt(dr0(1)*dr0(1) + dr0(2)*dr0(2) + dr0(3)*dr0(3))
                rsum = r1(i) + r1(j)
                if (eleidx(i) == 1 .and. eleidx(j) == 1) then
                    rcut = 0.90D0
                else if (eleidx(i) == 1 .or. eleidx(j) == 1) then
                    rcut = min(1.25D0 * rsum, rsum + 0.32D0)
                else
                    rcut = min(1.24D0 * rsum, rsum + 0.40D0)
                end if
                if (d > rcut + 0.50D0) then
                    if (nbond >= maxbond) then
                        ierr = 3
                        deallocate(deg, b_rat, alive)
                        return
                    end if
                    cval = int(conn_in(i, j))
                    if (cval == 2) then
                        d_est = r2(i) + r2(j)
                    else if (cval == 3) then
                        d_est = r3(i) + r3(j)
                    else if (cval == 4) then
                        d_est = 0.5D0 * (r1(i) + r1(j) + r2(i) + r2(j))
                    else
                        d_est = rsum
                    end if
                    nbond = nbond + 1
                    b_i(nbond) = i
                    b_j(nbond) = j
                    b_shift(:, nbond) = 0
                    b_len(nbond) = d_est
                    b_long(nbond) = .true.
                    b_rat(nbond) = 0.90D0
                    alive(nbond) = .true.
                    n_xcell_conn = n_xcell_conn + 1
                end if
            end do
        end do
    end if
else
    ! 1D/2D/3D PBC exact lattice shift search (handles skewed cells & unwrapped coordinates)
    s_rad = 0
    do p = 1, pbc_dim
        s_rad(p) = min(6, max(1, ceiling(4.2D0 / max(0.5D0, cell_h(p)))))
    end do

    do i = 1, natm
        if (skip_metal_bonds .and. mmff94_is_metal_ion(eleidx(i))) cycle
        do j = i, natm
            if (skip_metal_bonds .and. mmff94_is_metal_ion(eleidx(j))) cycle
            dr0(:) = xyz_ang(:, j) - xyz_ang(:, i)
            s0 = 0
            if (i /= j) then
                do q = 1, pbc_dim
                    proj(q) = dot_product(cellv_ang(:, q), dr0)
                end do
                do p = 1, pbc_dim
                    f_p = 0.0D0
                    do q = 1, pbc_dim
                        f_p = f_p + ginv(p, q) * proj(q)
                    end do
                    s0(p) = -nint(f_p)
                end do
            end if

            rsum = r1(i) + r1(j)
            if (eleidx(i) == 1 .and. eleidx(j) == 1) then
                rcut = 0.90D0
            else if (eleidx(i) == 1 .or. eleidx(j) == 1) then
                rcut = min(1.25D0 * rsum, rsum + 0.32D0)
            else
                rcut = min(1.24D0 * rsum, rsum + 0.40D0)
            end if

            do ds3 = -s_rad(3), s_rad(3)
                s(3) = s0(3) + ds3
                do ds2 = -s_rad(2), s_rad(2)
                    s(2) = s0(2) + ds2
                    do ds1 = -s_rad(1), s_rad(1)
                        s(1) = s0(1) + ds1
                        if (i == j) then
                            ! Canonical half-space for self-image bonds (avoid (0,0,0) and -s duplicates)
                            canon_pos = .false.
                            if (s(1) > 0) then
                                canon_pos = .true.
                            else if (s(1) == 0 .and. s(2) > 0) then
                                canon_pos = .true.
                            else if (s(1) == 0 .and. s(2) == 0 .and. s(3) > 0) then
                                canon_pos = .true.
                            end if
                            if (.not. canon_pos) cycle
                        end if
                        dvec(:) = dr0(:)
                        do p = 1, pbc_dim
                            if (s(p) /= 0) dvec(:) = dvec(:) + dble(s(p)) * cellv_ang(:, p)
                        end do
                        d2 = dvec(1)*dvec(1) + dvec(2)*dvec(2) + dvec(3)*dvec(3)
                        if (d2 < 0.0625D0) then
                            ierr = 2
                            deallocate(deg, b_rat, alive)
                            return
                        end if
                        if (d2 > 16.0D0) cycle
                        d = sqrt(d2)
                        if (d < 0.40D0) cycle
                        if (d <= rcut) then
                            if (nbond >= maxbond) then
                                ierr = 3
                                deallocate(deg, b_rat, alive)
                                return
                            end if
                            nbond = nbond + 1
                            b_i(nbond) = i
                            b_j(nbond) = j
                            b_shift(:, nbond) = s(:)
                            b_len(nbond) = d
                            b_long(nbond) = .false.
                            b_rat(nbond) = d / rsum
                            alive(nbond) = .true.
                        end if
                    end do
                end do
            end do
        end do
    end do
end if

deg = 0
do k = 1, nbond
    deg(b_i(k)) = deg(b_i(k)) + 1
    deg(b_j(k)) = deg(b_j(k)) + 1
end do

do n_drop = 1, nbond
    any_over = .false.
    worst_k = 0
    worst_rat = -1.0D0
    do k = 1, nbond
        if (.not. alive(k)) cycle
        u = b_i(k); v = b_j(k)
        if ((eleidx(u) == 1 .and. deg(u) > 1) .or. (eleidx(v) == 1 .and. deg(v) > 1)) then
            any_over = .true.
            if (b_rat(k) > worst_rat) then
                worst_rat = b_rat(k); worst_k = k
            end if
        end if
    end do
    if (.not. any_over) then
        do k = 1, nbond
            if (.not. alive(k)) cycle
            u = b_i(k); v = b_j(k)
            mc_u = mmff94_max_coord(eleidx(u))
            mc_v = mmff94_max_coord(eleidx(v))
            if (deg(u) > mc_u .or. deg(v) > mc_v) then
                any_over = .true.
                ratio = b_rat(k)
                if (deg(u) > mc_u .and. deg(v) > mc_v) ratio = ratio + 1.0D0
                if (ratio > worst_rat) then
                    worst_rat = ratio; worst_k = k
                end if
            end if
        end do
    end if
    if (.not. any_over .or. worst_k == 0) exit
    alive(worst_k) = .false.
    deg(b_i(worst_k)) = deg(b_i(worst_k)) - 1
    deg(b_j(worst_k)) = deg(b_j(worst_k)) - 1
end do

j = 0
do k = 1, nbond
    if (alive(k)) then
        j = j + 1
        b_i(j) = b_i(k)
        b_j(j) = b_j(k)
        b_shift(:, j) = b_shift(:, k)
        b_len(j) = b_len(k)
        b_long(j) = b_long(k)
    end if
end do
nbond = j
deallocate(deg, b_rat, alive)
end subroutine


!!---- Compute local 3D geometry descriptors for each atom (PBC & cross-cell aware)
subroutine mmff94_local_geom(natm,xyz_ang,pbc_dim,cellv_ang,nbond,b_i,b_j,b_shift,b_long, &
                             maxnb,nnb,nb_atm,nb_bnd,ang_deg,oop_dist)
implicit none
integer,intent(in) :: natm,pbc_dim,nbond,maxnb,nnb(natm),nb_atm(maxnb,natm),nb_bnd(maxnb,natm)
integer,intent(in) :: b_i(max(1,nbond)),b_j(max(1,nbond)),b_shift(3,max(1,nbond))
logical,intent(in) :: b_long(max(1,nbond))
real*8,intent(in) :: xyz_ang(3,natm),cellv_ang(3,3)
real*8,intent(out) :: ang_deg(natm),oop_dist(natm)

integer :: i,k,e1,e2,e3,a1,a2,a3,n_short,sh_idx(3)
real*8 :: v1(3),v2(3),v3(3),u1(3),u2(3),nrm(3),r1,r2,r3,cn,cs,s_ang,th
real*8,parameter :: rad2deg = 57.29577951308232D0

ang_deg = 0.0D0
oop_dist = 0.0D0

do i = 1, natm
    if (nnb(i) == 2) then
        e1 = nb_bnd(1, i); e2 = nb_bnd(2, i)
        if (b_long(e1) .or. b_long(e2)) then
            ang_deg(i) = 120.0D0
            cycle
        end if
        a1 = nb_atm(1, i); a2 = nb_atm(2, i)
        call mmff94_bond_vec(i, a1, e1, v1)
        call mmff94_bond_vec(i, a2, e2, v2)
        r1 = sqrt(sum(v1*v1)); r2 = sqrt(sum(v2*v2))
        if (r1 > 1.0D-6 .and. r2 > 1.0D-6) then
            cs = max(-1.0D0, min(1.0D0, dot_product(v1, v2) / (r1 * r2)))
            ang_deg(i) = acos(cs) * rad2deg
        end if
    else if (nnb(i) == 3) then
        n_short = 0
        do k = 1, 3
            if (.not. b_long(nb_bnd(k, i))) then
                n_short = n_short + 1
                sh_idx(n_short) = k
            end if
        end do
        if (n_short == 3) then
            e1 = nb_bnd(1, i); e2 = nb_bnd(2, i); e3 = nb_bnd(3, i)
            a1 = nb_atm(1, i); a2 = nb_atm(2, i); a3 = nb_atm(3, i)
            call mmff94_bond_vec(i, a1, e1, v1)
            call mmff94_bond_vec(i, a2, e2, v2)
            call mmff94_bond_vec(i, a3, e3, v3)
            r1 = sqrt(sum(v1*v1)); r2 = sqrt(sum(v2*v2)); r3 = sqrt(sum(v3*v3))
            s_ang = 0.0D0
            if (r1 > 1.0D-6 .and. r2 > 1.0D-6) then
                cs = max(-1.0D0, min(1.0D0, dot_product(v1, v2) / (r1 * r2)))
                s_ang = s_ang + acos(cs) * rad2deg
            end if
            if (r2 > 1.0D-6 .and. r3 > 1.0D-6) then
                cs = max(-1.0D0, min(1.0D0, dot_product(v2, v3) / (r2 * r3)))
                s_ang = s_ang + acos(cs) * rad2deg
            end if
            if (r1 > 1.0D-6 .and. r3 > 1.0D-6) then
                cs = max(-1.0D0, min(1.0D0, dot_product(v1, v3) / (r1 * r3)))
                s_ang = s_ang + acos(cs) * rad2deg
            end if
            ang_deg(i) = s_ang
            u1 = v2 - v1
            u2 = v3 - v1
            nrm(1) = u1(2)*u2(3) - u1(3)*u2(2)
            nrm(2) = u1(3)*u2(1) - u1(1)*u2(3)
            nrm(3) = u1(1)*u2(2) - u1(2)*u2(1)
            cn = sqrt(sum(nrm*nrm))
            if (cn > 1.0D-6) then
                oop_dist(i) = abs(dot_product(-v1, nrm)) / cn
            end if
        else if (n_short == 2) then
            e1 = nb_bnd(sh_idx(1), i); e2 = nb_bnd(sh_idx(2), i)
            a1 = nb_atm(sh_idx(1), i); a2 = nb_atm(sh_idx(2), i)
            call mmff94_bond_vec(i, a1, e1, v1)
            call mmff94_bond_vec(i, a2, e2, v2)
            r1 = sqrt(sum(v1*v1)); r2 = sqrt(sum(v2*v2))
            if (r1 > 1.0D-6 .and. r2 > 1.0D-6) then
                cs = max(-1.0D0, min(1.0D0, dot_product(v1, v2) / (r1 * r2)))
                th = acos(cs) * rad2deg
                if (th >= 114.0D0) then
                    ang_deg(i) = 360.0D0
                    oop_dist(i) = 0.0D0
                else
                    ang_deg(i) = 3.0D0 * th
                    oop_dist(i) = 0.40D0
                end if
            else
                ang_deg(i) = 355.0D0
                oop_dist(i) = 0.05D0
            end if
        else
            ang_deg(i) = 355.0D0
            oop_dist(i) = 0.05D0
        end if
    end if
end do
contains
    subroutine mmff94_bond_vec(u_in,v_in,e_in,vec_out)
    integer,intent(in) :: u_in,v_in,e_in
    real*8,intent(out) :: vec_out(3)
    integer :: pp
    vec_out(:) = xyz_ang(:, v_in) - xyz_ang(:, u_in)
    if (pbc_dim > 0) then
        if (b_i(e_in) == u_in) then
            do pp = 1, pbc_dim
                if (b_shift(pp, e_in) /= 0) vec_out(:) = vec_out(:) + dble(b_shift(pp, e_in)) * cellv_ang(:, pp)
            end do
        else
            do pp = 1, pbc_dim
                if (b_shift(pp, e_in) /= 0) vec_out(:) = vec_out(:) - dble(b_shift(pp, e_in)) * cellv_ang(:, pp)
            end do
        end if
    end if
    end subroutine
end subroutine


!!---- Enumerate allowed closed-shell atomic states (need = V - deg, q = fchg, cost)
subroutine mmff94_atom_states(u,natm,eleidx,maxnb,nnb,nb_atm,nb_bnd,b_len, &
                              ang_deg,oop_dist,in_ring56,maxst,nst,st_need,st_q,st_cost)
implicit none
integer,intent(in) :: u,natm,eleidx(natm),maxnb,nnb(natm),nb_atm(maxnb,natm),nb_bnd(maxnb,natm)
real*8,intent(in) :: b_len(*),ang_deg(natm),oop_dist(natm)
logical,intent(in) :: in_ring56(natm)
integer,intent(in) :: maxst
integer,intent(out) :: nst,st_need(maxst),st_q(maxst)
real*8,intent(out) :: st_cost(maxst)

integer :: z,d,k,k2,v,v2,nTermO,nTermOS,nN_nbr,nH_nbr,nUnsat,nTermO_on_S
real*8 :: min_blen,d_no,c_np,c_om,c_nm
logical :: adj_lin_n,adj_c1,adj_so2_2o,adj_so2_any,adj_p_cl,adj_s_34,adj_c_o2,adj_ring56_c

z = eleidx(u)
d = nnb(u)
nst = 0

nTermO = 0; nTermOS = 0; nN_nbr = 0; nH_nbr = 0; nTermO_on_S = 0
min_blen = 9.9D0; d_no = 9.9D0
adj_lin_n = .false.; adj_c1 = .false.; adj_so2_2o = .false.; adj_so2_any = .false.
adj_p_cl = .false.; adj_s_34 = .false.; adj_c_o2 = .false.; adj_ring56_c = .false.

do k = 1, d
    v = nb_atm(k, u)
    if (b_len(nb_bnd(k, u)) < min_blen) min_blen = b_len(nb_bnd(k, u))
    if (eleidx(v) == 8 .and. nnb(v) == 1) then
        nTermO = nTermO + 1
        d_no = min(d_no, b_len(nb_bnd(k, u)))
    end if
    if ((eleidx(v) == 8 .or. eleidx(v) == 16) .and. nnb(v) == 1) nTermOS = nTermOS + 1
    if (eleidx(v) == 7) nN_nbr = nN_nbr + 1
    if (eleidx(v) == 1) nH_nbr = nH_nbr + 1
    if (eleidx(v) == 7 .and. nnb(v) == 2 .and. ang_deg(v) > 150.0D0) adj_lin_n = .true.
    if (eleidx(v) == 6 .and. nnb(v) == 1) adj_c1 = .true.
    if (eleidx(v) == 15 .or. eleidx(v) == 17) adj_p_cl = .true.
    if (eleidx(v) == 16 .and. nnb(v) >= 3) then
        adj_s_34 = .true.
        nUnsat = 0
        do k2 = 1, nnb(v)
            v2 = nb_atm(k2, v)
            if (eleidx(v2) == 8 .and. nnb(v2) == 1) nUnsat = nUnsat + 1
        end do
        nTermO_on_S = max(nTermO_on_S, nUnsat)
        if (nnb(v) == 4 .and. nUnsat >= 2) adj_so2_any = .true.
        if (nnb(v) == 4 .and. nUnsat == 2) adj_so2_2o = .true.
    end if
    if (eleidx(v) == 6 .and. nnb(v) == 3) then
        if (in_ring56(v)) adj_ring56_c = .true.
        nUnsat = 0
        do k2 = 1, nnb(v)
            v2 = nb_atm(k2, v)
            if ((eleidx(v2) == 8 .or. eleidx(v2) == 16) .and. nnb(v2) == 1) nUnsat = nUnsat + 1
        end do
        if (nUnsat >= 2) adj_c_o2 = .true.
    end if
end do

select case (z)
case (1) ! H
    if (d == 1) then
        nst = 1; st_need(1) = 0; st_q(1) = 0; st_cost(1) = 0.0D0
    else
        nst = 2
        st_need(1) = 0; st_q(1) = 1;  st_cost(1) = 0.0D0
        st_need(2) = 0; st_q(2) = -1; st_cost(2) = 2.0D0
    end if

case (6) ! C
    if (d == 4) then
        nst = 1; st_need(1) = 0; st_q(1) = 0; st_cost(1) = 0.0D0
    else if (d == 3) then
        nst = 1; st_need(1) = 1; st_q(1) = 0; st_cost(1) = 0.0D0
        nst = nst + 1; st_need(nst) = 0; st_q(nst) = -1
        if (oop_dist(u) > 0.25D0) then
            st_cost(nst) = 4.2D0
        else
            st_cost(nst) = 6.5D0
        end if
        nst = nst + 1; st_need(nst) = 0; st_q(nst) = 1; st_cost(nst) = 9.0D0
    else if (d == 2) then
        nst = 2
        st_need(1) = 2; st_q(1) = 0;  st_cost(1) = 0.0D0
        st_need(2) = 1; st_q(2) = -1; st_cost(2) = 9.0D0
    else if (d == 1) then
        nst = 1; st_need(1) = 2; st_q(1) = -1; st_cost(1) = 0.5D0
    else
        nst = 1; st_need(1) = 0; st_q(1) = 0; st_cost(1) = 15.0D0
    end if

case (7) ! N
    if (d == 4) then
        nst = 1; st_need(1) = 0; st_q(1) = 1; st_cost(1) = 0.0D0
    else if (d == 3) then
        if (nTermO >= 2) then
            ! Nitro or nitrate: MUST be N+ with 1 double bond (V=4, q=+1)
            nst = 1; st_need(1) = 1; st_q(1) = 1; st_cost(1) = 0.0D0
        else if (nTermO == 1 .and. (in_ring56(u) .or. (nH_nbr == 0 .and. d_no < 1.36D0 .and. ang_deg(u) > 348.0D0))) then
            ! sp2 N-oxide (pyridine/azole N-oxide, nitrone): N+ with 1 double bond
            nst = 2
            st_need(1) = 1; st_q(1) = 1; st_cost(1) = 0.0D0
            st_need(2) = 0; st_q(2) = 0; st_cost(2) = 3.5D0
        else if (nTermO == 1) then
            ! Hydroxamate / N-hydroxyamide anion (-NH-O-): neutral N is primary!
            nst = 2
            st_need(1) = 0; st_q(1) = 0; st_cost(1) = 0.0D0
            st_need(2) = 1; st_q(2) = 1; st_cost(2) = 2.0D0
        else
            ! Neutral trivalent N vs planar cationic sp2 N+
            if (ang_deg(u) > 350.0D0 .and. oop_dist(u) < 0.20D0) then
                if (in_ring56(u)) then
                    c_np = 1.2D0
                else if (adj_ring56_c) then
                    c_np = 2.4D0
                else
                    c_np = 1.8D0
                end if
            else if (ang_deg(u) > 340.0D0) then
                c_np = 4.0D0
            else
                c_np = 11.0D0
            end if
            nst = 2
            st_need(1) = 0; st_q(1) = 0; st_cost(1) = 0.0D0
            st_need(2) = 1; st_q(2) = 1; st_cost(2) = c_np
        end if
    else if (d == 2) then
        if (ang_deg(u) > 152.0D0) then
            nst = 3
            st_need(1) = 2; st_q(1) = 1;  st_cost(1) = 0.0D0
            st_need(2) = 1; st_q(2) = 0;  st_cost(2) = 2.0D0
            st_need(3) = 0; st_q(3) = -1; st_cost(3) = 6.0D0
        else
            if (adj_so2_any) then
                ! Sulfonamide/sulfonylimine N(d=2): neutral =N- is primary (0.0);
                ! deprotonated [N-] is 1.0 (strongly favored over SO2 O- at 2.2)
                nst = 2
                st_need(1) = 1; st_q(1) = 0;  st_cost(1) = 0.0D0
                st_need(2) = 0; st_q(2) = -1; st_cost(2) = 1.0D0
            else
                if (in_ring56(u)) then
                    c_nm = 1.8D0
                else
                    c_nm = 3.0D0
                end if
                nst = 3
                st_need(1) = 1; st_q(1) = 0;  st_cost(1) = 0.0D0
                st_need(2) = 0; st_q(2) = -1; st_cost(2) = c_nm
                st_need(3) = 2; st_q(3) = 1;  st_cost(3) = 7.0D0
            end if
        end if
    else if (d == 1) then
        if (adj_lin_n) then
            if (min_blen < 1.125D0) then
                ! Short N#N triple bond (diazonium R-N+#N)
                nst = 2
                st_need(1) = 2; st_q(1) = 0;  st_cost(1) = 0.0D0
                st_need(2) = 1; st_q(2) = -1; st_cost(2) = 1.2D0
            else
                ! Azide/diazo terminal N (=N+=N-)
                nst = 2
                st_need(1) = 1; st_q(1) = -1; st_cost(1) = 0.0D0
                st_need(2) = 2; st_q(2) = 0;  st_cost(2) = 0.6D0
            end if
        else
            nst = 2
            st_need(1) = 2; st_q(1) = 0;  st_cost(1) = 0.0D0
            st_need(2) = 1; st_q(2) = -1; st_cost(2) = 4.0D0
        end if
    else
        nst = 1; st_need(1) = 0; st_q(1) = 0; st_cost(1) = 15.0D0
    end if

case (8) ! O
    if (d == 3) then
        nst = 1; st_need(1) = 0; st_q(1) = 1; st_cost(1) = 0.0D0
    else if (d == 2) then
        nst = 2
        st_need(1) = 0; st_q(1) = 0; st_cost(1) = 0.0D0
        ! Lower cost for O=+ when C-O is very short (~1.29A, O-protonated amide)
        if (min_blen < 1.31D0) then
            st_need(2) = 1; st_q(2) = 1; st_cost(2) = 2.2D0
        else
            st_need(2) = 1; st_q(2) = 1; st_cost(2) = 5.5D0
        end if
    else if (d == 1) then
        if (nH_nbr == 1) then
            nst = 1; st_need(1) = 0; st_q(1) = -1; st_cost(1) = 0.0D0
        else if (adj_c1) then
            nst = 2
            st_need(1) = 2; st_q(1) = 1;  st_cost(1) = 0.5D0
            st_need(2) = 1; st_q(2) = 0;  st_cost(2) = 3.0D0
        else
            if (adj_so2_2o) then
                ! Sulfone / sulfonamide SO2 oxygens strongly prefer S=O over S-O-
                c_om = 2.4D0
            else if (adj_c_o2 .or. adj_p_cl .or. adj_s_34 .or. nN_nbr == 1) then
                c_om = 0.2D0
            else if (min_blen > 1.31D0) then
                c_om = 0.8D0
            else
                c_om = 2.6D0
            end if
            nst = 2
            st_need(1) = 1; st_q(1) = 0;  st_cost(1) = 0.0D0
            st_need(2) = 0; st_q(2) = -1; st_cost(2) = c_om
        end if
    else
        nst = 1; st_need(1) = 0; st_q(1) = -2; st_cost(1) = 5.0D0
    end if

case (9) ! F
    if (d == 1) then
        nst = 1; st_need(1) = 0; st_q(1) = 0; st_cost(1) = 0.0D0
    else
        nst = 1; st_need(1) = 0; st_q(1) = -1; st_cost(1) = 0.0D0
    end if

case (14) ! Si
    nst = 1; st_need(1) = 0; st_q(1) = 0; st_cost(1) = 0.0D0

case (15) ! P
    if (d == 4) then
        if (nTermOS >= 1) then
            nst = 2
            st_need(1) = 1; st_q(1) = 0; st_cost(1) = 0.0D0
            st_need(2) = 0; st_q(2) = 1; st_cost(2) = 3.0D0
        else
            nst = 2
            st_need(1) = 0; st_q(1) = 1; st_cost(1) = 0.0D0
            st_need(2) = 1; st_q(2) = 0; st_cost(2) = 0.5D0
        end if
    else if (d == 3) then
        nst = 2
        st_need(1) = 0; st_q(1) = 0; st_cost(1) = 0.0D0
        st_need(2) = 1; st_q(2) = 1; st_cost(2) = 6.0D0
    else if (d == 2) then
        nst = 1; st_need(1) = 1; st_q(1) = 0; st_cost(1) = 0.0D0
    else
        nst = 1; st_need(1) = 0; st_q(1) = 0; st_cost(1) = 10.0D0
    end if

case (16) ! S
    if (d == 4) then
        if (nTermOS >= 1 .or. nN_nbr >= 1) then
            nst = 3
            st_need(1) = 2; st_q(1) = 0; st_cost(1) = 0.0D0
            st_need(2) = 1; st_q(2) = 1; st_cost(2) = 4.0D0
            st_need(3) = 0; st_q(3) = 2; st_cost(3) = 8.0D0
        else
            nst = 2
            st_need(1) = 2; st_q(1) = 0; st_cost(1) = 1.0D0
            st_need(2) = 0; st_q(2) = 2; st_cost(2) = 4.0D0
        end if
    else if (d == 3) then
        if (nTermOS == 2) then
            nst = 2
            st_need(1) = 1; st_q(1) = 0; st_cost(1) = 0.0D0
            st_need(2) = 3; st_q(2) = 0; st_cost(2) = 0.4D0
        else if (nTermOS == 1 .or. nN_nbr >= 1) then
            nst = 2
            st_need(1) = 1; st_q(1) = 0; st_cost(1) = 0.0D0
            st_need(2) = 0; st_q(2) = 1; st_cost(2) = 3.5D0
        else
            nst = 2
            st_need(1) = 0; st_q(1) = 1; st_cost(1) = 0.0D0
            st_need(2) = 1; st_q(2) = 0; st_cost(2) = 2.0D0
        end if
    else if (d == 2) then
        if (nTermO == 1) then
            nst = 2
            st_need(1) = 2; st_q(1) = 0; st_cost(1) = 0.2D0
            st_need(2) = 0; st_q(2) = 0; st_cost(2) = 0.0D0
        else
            nst = 2
            st_need(1) = 0; st_q(1) = 0; st_cost(1) = 0.0D0
            st_need(2) = 1; st_q(2) = 1; st_cost(2) = 5.5D0
        end if
    else if (d == 1) then
        nst = 2
        st_need(1) = 1; st_q(1) = 0;  st_cost(1) = 0.0D0
        if (adj_c_o2 .or. adj_p_cl .or. adj_s_34) then
            st_need(2) = 0; st_q(2) = -1; st_cost(2) = 0.3D0
        else if (min_blen > 1.74D0) then
            st_need(2) = 0; st_q(2) = -1; st_cost(2) = 0.8D0
        else
            st_need(2) = 0; st_q(2) = -1; st_cost(2) = 2.2D0
        end if
    else
        nst = 1; st_need(1) = 0; st_q(1) = -2; st_cost(1) = 5.0D0
    end if

case (17) ! Cl
    if (d == 4 .and. nTermO == 4) then
        nst = 1; st_need(1) = 3; st_q(1) = 0; st_cost(1) = 0.0D0
    else if (d == 3 .and. nTermO == 3) then
        nst = 1; st_need(1) = 2; st_q(1) = 0; st_cost(1) = 0.0D0
    else if (d == 1) then
        nst = 1; st_need(1) = 0; st_q(1) = 0; st_cost(1) = 0.0D0
    else if (d == 0) then
        nst = 1; st_need(1) = 0; st_q(1) = -1; st_cost(1) = 0.0D0
    else
        nst = 1; st_need(1) = 0; st_q(1) = 0; st_cost(1) = 10.0D0
    end if

case (35, 53) ! Br, I
    if (d == 1) then
        nst = 1; st_need(1) = 0; st_q(1) = 0; st_cost(1) = 0.0D0
    else if (d == 0) then
        nst = 1; st_need(1) = 0; st_q(1) = -1; st_cost(1) = 0.0D0
    else
        nst = 1; st_need(1) = 0; st_q(1) = 0; st_cost(1) = 10.0D0
    end if

case (3, 11, 19) ! Li+, Na+, K+
    nst = 1; st_need(1) = 0; st_q(1) = 1; st_cost(1) = 0.0D0
case (12, 20, 30) ! Mg2+, Ca2+, Zn2+
    nst = 1; st_need(1) = 0; st_q(1) = 2; st_cost(1) = 0.0D0
case (29) ! Cu+ / Cu2+
    nst = 2
    st_need(1) = 0; st_q(1) = 1; st_cost(1) = 0.0D0
    st_need(2) = 0; st_q(2) = 2; st_cost(2) = 0.1D0
case (26) ! Fe2+ / Fe3+
    nst = 2
    st_need(1) = 0; st_q(1) = 2; st_cost(1) = 0.0D0
    st_need(2) = 0; st_q(2) = 3; st_cost(2) = 0.1D0

case default
    nst = 1; st_need(1) = 0; st_q(1) = 0; st_cost(1) = 0.0D0
end select
end subroutine


!!---- Count how many 5- or 6-membered rings inside an island are Huckel 6-pi
!!     aromatic under a candidate (cur_q, sol_bo) assignment. Used to award
!!     aromaticity stabilization when choosing among competing resonance forms.
integer function mmff94_count_island_arom(nv,ne,loc_z,loc_deg_tot,loc_eu,loc_ev, &
                 v_deg,v_adj_e,v_adj_u,cur_q,sol_bo,nr_loc,rlen_loc,ratms_loc)
implicit none
integer,intent(in) :: nv,ne,loc_z(nv),loc_deg_tot(nv),loc_eu(ne),loc_ev(ne)
integer,intent(in) :: v_deg(nv),v_adj_e(12,nv),v_adj_u(12,nv)
integer,intent(in) :: cur_q(nv),sol_bo(ne),nr_loc,rlen_loc(*),ratms_loc(6,*)

integer :: ir,j,k,u,v,nxt,e,rlen,pi_e,tbo(nv),val_e,lp,norbs,npass
logical :: has_mult(nv),is_sp2(nv),r_arom(max(1,nr_loc)),a_arom(nv)
logical :: has_nos,exo_dbl,can_ar,in_r,is_conj

mmff94_count_island_arom = 0
if (nr_loc <= 0) return

tbo = loc_deg_tot
has_mult = .false.
do e = 1, ne
    if (sol_bo(e) > 1) then
        tbo(loc_eu(e)) = tbo(loc_eu(e)) + (sol_bo(e) - 1)
        tbo(loc_ev(e)) = tbo(loc_ev(e)) + (sol_bo(e) - 1)
        has_mult(loc_eu(e)) = .true.
        has_mult(loc_ev(e)) = .true.
    end if
end do

is_sp2 = .false.
do u = 1, nv
    if (loc_z(u) == 6) then
        val_e = 4
    else if (loc_z(u) == 7) then
        val_e = 5
    else
        is_sp2(u) = .true.; cycle
    end if
    lp = max(0, (val_e - cur_q(u) - tbo(u)) / 2)
    norbs = loc_deg_tot(u) + lp
    if (norbs == 3) then
        is_sp2(u) = .true.
    else if (norbs == 4 .and. loc_deg_tot(u) <= 3) then
        is_conj = .false.
        do k = 1, v_deg(u)
            if (has_mult(v_adj_u(k, u))) then
                is_conj = .true.; exit
            end if
        end do
        is_sp2(u) = is_conj
    end if
end do

r_arom = .false.; a_arom = .false.
do npass = 1, 3
    do ir = 1, nr_loc
        if (r_arom(ir)) cycle
        rlen = rlen_loc(ir)
        can_ar = .true.; has_nos = .false.; exo_dbl = .false.; pi_e = 0
        do j = 1, rlen
            u = ratms_loc(j, ir)
            if ((loc_z(u) == 6 .or. loc_z(u) == 7) .and. (.not. is_sp2(u))) then
                can_ar = .false.; exit
            end if
            if (loc_z(u) == 7 .or. loc_z(u) == 8 .or. &
                (loc_z(u) == 16 .and. loc_deg_tot(u) == 2)) has_nos = .true.
            if (j == rlen) then
                nxt = ratms_loc(1, ir)
            else
                nxt = ratms_loc(j + 1, ir)
            end if
            e = 0
            do k = 1, v_deg(u)
                if (v_adj_u(k, u) == nxt) then
                    e = v_adj_e(k, u); exit
                end if
            end do
            is_conj = .false.
            if (e > 0) is_conj = (sol_bo(e) == 2)
            if (is_conj) then
                pi_e = pi_e + 2
            else if (loc_z(u) == 6 .or. (loc_z(u) == 7 .and. tbo(u) == 4)) then
                do k = 1, v_deg(u)
                    v = v_adj_u(k, u); e = v_adj_e(k, u)
                    if (sol_bo(e) /= 2) cycle
                    in_r = .false.
                    do nxt = 1, rlen
                        if (ratms_loc(nxt, ir) == v) then
                            in_r = .true.; exit
                        end if
                    end do
                    if (in_r) cycle
                    if (a_arom(v)) then
                        pi_e = pi_e + 1
                    else
                        exo_dbl = .true.
                    end if
                end do
            end if
        end do
        if (.not. can_ar) cycle
        if (has_nos .and. (.not. exo_dbl) .and. mod(rlen, 2) == 1) pi_e = pi_e + 2
        if (pi_e == 6) then
            r_arom(ir) = .true.
            do j = 1, rlen
                a_arom(ratms_loc(j, ir)) = .true.
            end do
        end if
    end do
end do

do ir = 1, nr_loc
    if (r_arom(ir)) mmff94_count_island_arom = mmff94_count_island_arom + 1
end do
end function


!!---- Solve a single unsaturated island for every reachable net island charge Q
subroutine mmff94_solve_island(nv,ne,loc_z,loc_deg_tot,loc_eu,loc_ev,e_cost,loc_maxadd, &
           nr_loc,rlen_loc,ratms_loc,maxst,nst,st_need,st_q,st_cost, &
           qmin,qmax,has_sol,best_cost,best_fchg,best_bo,ambig_q)
implicit none
integer,intent(in) :: nv,ne,loc_z(nv),loc_deg_tot(nv),loc_eu(ne),loc_ev(ne)
integer,intent(in) :: loc_maxadd(ne),nr_loc,rlen_loc(*),ratms_loc(6,*)
integer,intent(in) :: maxst,nst(nv),st_need(maxst,nv),st_q(maxst,nv)
real*8,intent(in) :: e_cost(3,ne),st_cost(maxst,nv)
integer,intent(in) :: qmin,qmax
logical,intent(out) :: has_sol(qmin:qmax),ambig_q(qmin:qmax)
real*8,intent(out) :: best_cost(qmin:qmax)
integer,intent(out) :: best_fchg(nv,qmin:qmax),best_bo(ne,qmin:qmax)

integer :: v_deg(nv),v_adj_e(12,nv),v_adj_u(12,nv)
integer :: i,e,u,v,min_q_rem(nv+1),max_q_rem(nv+1)
integer :: cur_need(nv),cur_q(nv),nstates_tried,max_states_lim
real*8 :: arom_max_bonus

has_sol = .false.
ambig_q = .false.
best_cost = 1.0D30
best_fchg = 0
best_bo = 1

v_deg = 0
do e = 1, ne
    u = loc_eu(e); v = loc_ev(e)
    if (v_deg(u) < 12) then
        v_deg(u) = v_deg(u) + 1; v_adj_e(v_deg(u), u) = e; v_adj_u(v_deg(u), u) = v
    end if
    if (v_deg(v) < 12) then
        v_deg(v) = v_deg(v) + 1; v_adj_e(v_deg(v), v) = e; v_adj_u(v_deg(v), v) = u
    end if
end do

if (nv > 22) then
    call mmff94_solve_large_island(nv,ne,loc_z,loc_eu,loc_ev,e_cost,loc_maxadd, &
         nr_loc,rlen_loc,ratms_loc,maxst,nst,st_need,st_q,st_cost,qmin,qmax, &
         has_sol,best_cost,best_fchg,best_bo)
    return
end if

min_q_rem(nv+1) = 0; max_q_rem(nv+1) = 0
do i = nv, 1, -1
    min_q_rem(i) = min_q_rem(i+1) + minval(st_q(1:nst(i), i))
    max_q_rem(i) = max_q_rem(i+1) + maxval(st_q(1:nst(i), i))
end do

arom_max_bonus = 1.4D0 * dble(nr_loc)
max_states_lim = 150000
nstates_tried = 0
call mmff94_dfs_states(1, nv, ne, loc_z, loc_deg_tot, loc_eu, loc_ev, &
     v_deg, v_adj_e, v_adj_u, loc_maxadd, e_cost, nr_loc, rlen_loc, ratms_loc, &
     arom_max_bonus, maxst, nst, st_need, st_q, st_cost, min_q_rem, max_q_rem, &
     qmin, qmax, 0, 0, 0, 0.0D0, cur_need, cur_q, has_sol, best_cost, best_fchg, &
     best_bo, ambig_q, nstates_tried, max_states_lim)
end subroutine


!!---- Recursive DFS over atom states with fast cost + rare-ion pruning and
!!     Huckel aromaticity stabilization bonus.
recursive subroutine mmff94_dfs_states(idx,nv,ne,loc_z,loc_deg_tot,loc_eu,loc_ev, &
           v_deg,v_adj_e,v_adj_u,max_add,e_cost,nr_loc,rlen_loc,ratms_loc,arom_max_bonus, &
           maxst,nst,st_need,st_q,st_cost,min_q_rem,max_q_rem, &
           qmin,qmax,q_acc,need_acc,n_rare,scost_acc,cur_need,cur_q, &
           has_sol,best_cost,best_fchg,best_bo,ambig_q,nstates_tried,max_states_lim)
implicit none
integer,intent(in) :: idx,nv,ne,loc_z(nv),loc_deg_tot(nv),loc_eu(ne),loc_ev(ne)
integer,intent(in) :: v_deg(nv),v_adj_e(12,nv),v_adj_u(12,nv),max_add(ne)
integer,intent(in) :: nr_loc,rlen_loc(*),ratms_loc(6,*)
integer,intent(in) :: maxst,nst(nv),st_need(maxst,nv),st_q(maxst,nv)
integer,intent(in) :: min_q_rem(nv+1),max_q_rem(nv+1),qmin,qmax
integer,intent(in) :: q_acc,need_acc,n_rare,max_states_lim
real*8,intent(in) :: e_cost(3,ne),st_cost(maxst,nv),arom_max_bonus,scost_acc
integer,intent(inout) :: cur_need(nv),cur_q(nv),nstates_tried
logical,intent(inout) :: has_sol(qmin:qmax),ambig_q(qmin:qmax)
real*8,intent(inout) :: best_cost(qmin:qmax)
integer,intent(inout) :: best_fchg(nv,qmin:qmax),best_bo(ne,qmin:qmax)

integer,external :: mmff94_count_island_arom
integer :: s,k,cap,e,sol_bo(ne),nd,q_new,nr_new,nar
real*8 :: sc_new,bo_cost,tot_c,best_lim,q_lim
logical :: found_bo,diff_fc

if (nstates_tried >= max_states_lim) return

if (idx > nv) then
    if (q_acc < qmin .or. q_acc > qmax) return
    if (mod(need_acc, 2) /= 0) return
    do k = 1, nv
        cap = 0
        do s = 1, v_deg(k)
            e = v_adj_e(s, k)
            cap = cap + min(max_add(e), cur_need(v_adj_u(s, k)))
        end do
        if (cur_need(k) > cap) return
    end do
    if (has_sol(q_acc)) then
        best_lim = best_cost(q_acc) + arom_max_bonus + 1.2D0
        if (scost_acc > best_lim) return
    else
        best_lim = 1.0D29
    end if
    nstates_tried = nstates_tried + 1
    call mmff94_match_bo(nv,ne,loc_eu,loc_ev,v_deg,v_adj_e,v_adj_u,max_add, &
         e_cost,cur_need,best_lim - scost_acc,found_bo,bo_cost,sol_bo)
    if (found_bo) then
        nar = mmff94_count_island_arom(nv,ne,loc_z,loc_deg_tot,loc_eu,loc_ev, &
              v_deg,v_adj_e,v_adj_u,cur_q,sol_bo,nr_loc,rlen_loc,ratms_loc)
        tot_c = scost_acc + bo_cost - 1.4D0 * dble(nar)
        if (.not. has_sol(q_acc)) then
            has_sol(q_acc) = .true.
            best_cost(q_acc) = tot_c
            best_fchg(:, q_acc) = cur_q(:)
            best_bo(:, q_acc) = sol_bo(:)
        else
            diff_fc = any(cur_q(:) /= best_fchg(:, q_acc))
            if (tot_c < best_cost(q_acc) - 1.0D-6) then
                if (diff_fc .and. (best_cost(q_acc) - tot_c) < 0.8D0) then
                    if (.not. mmff94_equiv_fchg(nv,loc_z,cur_q,best_fchg(:,q_acc))) then
                        ambig_q(q_acc) = .true.
                    end if
                else if (diff_fc .and. (best_cost(q_acc) - tot_c) >= 0.8D0) then
                    ambig_q(q_acc) = .false.
                end if
                best_cost(q_acc) = tot_c
                best_fchg(:, q_acc) = cur_q(:)
                best_bo(:, q_acc) = sol_bo(:)
            else if (diff_fc .and. (tot_c - best_cost(q_acc)) < 0.8D0) then
                if (.not. mmff94_equiv_fchg(nv,loc_z,cur_q,best_fchg(:,q_acc))) then
                    ambig_q(q_acc) = .true.
                end if
            end if
        end if
    end if
    return
end if

! Prune by reachable charge range
if (q_acc + min_q_rem(idx) > qmax .or. q_acc + max_q_rem(idx) < qmin) return
! Prune excessive state cost early (prevents combinatorial blowup on large conjugated systems)
if (scost_acc > 18.0D0) return
if (qmin == qmax .and. has_sol(qmin)) then
    if (scost_acc > best_cost(qmin) + arom_max_bonus + 1.2D0) return
end if

cap = 0
do s = 1, v_deg(idx)
    cap = cap + max_add(v_adj_e(s, idx))
end do

do s = 1, nst(idx)
    nd = st_need(s, idx)
    if (nd > cap) cycle
    q_new = q_acc + st_q(s, idx)
    if (q_new + min_q_rem(idx+1) > qmax .or. q_new + max_q_rem(idx+1) < qmin) cycle
    nr_new = n_rare
    if (st_cost(s, idx) >= 4.0D0) nr_new = nr_new + 1
    if (nr_new > 2) cycle
    sc_new = scost_acc + st_cost(s, idx)
    if (sc_new > 18.0D0) cycle
    cur_need(idx) = nd
    cur_q(idx) = st_q(s, idx)
    call mmff94_dfs_states(idx+1,nv,ne,loc_z,loc_deg_tot,loc_eu,loc_ev, &
         v_deg,v_adj_e,v_adj_u,max_add,e_cost,nr_loc,rlen_loc,ratms_loc,arom_max_bonus, &
         maxst,nst,st_need,st_q,st_cost,min_q_rem,max_q_rem, &
         qmin,qmax,q_new,need_acc+nd,nr_new,sc_new,cur_need,cur_q, &
         has_sol,best_cost,best_fchg,best_bo,ambig_q,nstates_tried,max_states_lim)
end do
contains
    logical function mmff94_equiv_fchg(n,z,q1,q2)
    integer,intent(in) :: n,z(n),q1(n),q2(n)
    integer :: ii,el_diff
    mmff94_equiv_fchg = .true.
    el_diff = 0
    do ii = 1, n
        if (q1(ii) /= q2(ii)) then
            if (el_diff == 0) then
                el_diff = z(ii)
            else if (z(ii) /= el_diff) then
                mmff94_equiv_fchg = .false.
                return
            end if
        end if
    end do
    end function
end subroutine


!!---- Exact branch-and-bound bond-order matcher for fixed cur_need(1:nv)
subroutine mmff94_match_bo(nv,ne,loc_eu,loc_ev,v_deg,v_adj_e,v_adj_u,max_add, &
                           e_cost,cur_need,cost_lim,found,best_c,best_bo)
implicit none
integer,intent(in) :: nv,ne,loc_eu(ne),loc_ev(ne)
integer,intent(in) :: v_deg(nv),v_adj_e(12,nv),v_adj_u(12,nv),max_add(ne)
real*8,intent(in) :: e_cost(3,ne),cost_lim
integer,intent(in) :: cur_need(nv)
logical,intent(out) :: found
real*8,intent(out) :: best_c
integer,intent(out) :: best_bo(ne)

integer :: rem_need(nv),e_state(ne),nodes
real*8 :: min_e_cost(ne),rem_lb

found = .false.
best_c = cost_lim
best_bo = 1

if (ne == 0) then
    if (all(cur_need == 0)) then
        found = .true.
        best_c = 0.0D0
    end if
    return
end if

rem_need = cur_need
e_state = -1
rem_lb = 0.0D0
do nodes = 1, ne
    if (max_add(nodes) >= 2) then
        min_e_cost(nodes) = min(e_cost(1,nodes), e_cost(2,nodes), e_cost(3,nodes))
    else if (max_add(nodes) == 1) then
        min_e_cost(nodes) = min(e_cost(1,nodes), e_cost(2,nodes))
    else
        min_e_cost(nodes) = e_cost(1,nodes)
    end if
    rem_lb = rem_lb + min_e_cost(nodes)
end do
nodes = 0
call mmff94_bo_bt(nv,ne,loc_eu,loc_ev,v_deg,v_adj_e,v_adj_u,max_add, &
     e_cost,min_e_cost,rem_need,e_state,0.0D0,rem_lb,found,best_c,best_bo,nodes)
end subroutine


recursive subroutine mmff94_bo_bt(nv,ne,loc_eu,loc_ev,v_deg,v_adj_e,v_adj_u,max_add, &
           e_cost,min_e_cost,rem_need_in,e_state_in,cur_c,cur_lb,found,best_c,best_bo,nodes)
implicit none
integer,intent(in) :: nv,ne,loc_eu(ne),loc_ev(ne)
integer,intent(in) :: v_deg(nv),v_adj_e(12,nv),v_adj_u(12,nv),max_add(ne)
real*8,intent(in) :: e_cost(3,ne),min_e_cost(ne),cur_c,cur_lb
integer,intent(in) :: rem_need_in(nv),e_state_in(ne)
logical,intent(inout) :: found
real*8,intent(inout) :: best_c
integer,intent(inout) :: best_bo(ne),nodes

integer :: rem_need(nv),e_state(ne)
integer :: u,v,k,e,nfree,cap,last_e,add_val,best_u,best_slack,pick_e,max_try,try_a
integer :: try_ord(3),ntry
real*8 :: c_now,lb_now,c_try
logical :: changed

if (cur_c + cur_lb >= best_c - 1.0D-9) return
nodes = nodes + 1
if (nodes > 30000) return

rem_need = rem_need_in
e_state = e_state_in
c_now = cur_c
lb_now = cur_lb

changed = .true.
do while (changed)
    changed = .false.
    do u = 1, nv
        if (rem_need(u) < 0) return
        nfree = 0; cap = 0; last_e = 0
        do k = 1, v_deg(u)
            e = v_adj_e(k, u)
            if (e_state(e) == -1) then
                v = v_adj_u(k, u)
                if (rem_need(u) == 0 .or. rem_need(v) == 0 .or. max_add(e) == 0) then
                    e_state(e) = 0
                    c_now = c_now + e_cost(1, e)
                    lb_now = lb_now - min_e_cost(e)
                    if (c_now + lb_now >= best_c - 1.0D-9) return
                    changed = .true.
                else
                    nfree = nfree + 1
                    last_e = e
                    cap = cap + min(max_add(e), rem_need(v))
                end if
            end if
        end do
        if (rem_need(u) > cap) return
        if (rem_need(u) > 0 .and. nfree == 1) then
            add_val = rem_need(u)
            if (add_val > max_add(last_e)) return
            v = loc_eu(last_e) + loc_ev(last_e) - u
            if (add_val > rem_need(v)) return
            e_state(last_e) = add_val
            rem_need(u) = 0
            rem_need(v) = rem_need(v) - add_val
            c_now = c_now + e_cost(add_val + 1, last_e)
            lb_now = lb_now - min_e_cost(last_e)
            if (c_now + lb_now >= best_c - 1.0D-9) return
            changed = .true.
        else if (rem_need(u) > 0 .and. rem_need(u) == cap) then
            do k = 1, v_deg(u)
                e = v_adj_e(k, u)
                if (e_state(e) == -1) then
                    v = v_adj_u(k, u)
                    add_val = min(max_add(e), rem_need(v))
                    if (add_val > rem_need(u)) return
                    e_state(e) = add_val
                    rem_need(u) = rem_need(u) - add_val
                    rem_need(v) = rem_need(v) - add_val
                    c_now = c_now + e_cost(add_val + 1, e)
                    lb_now = lb_now - min_e_cost(e)
                    if (c_now + lb_now >= best_c - 1.0D-9) return
                    changed = .true.
                end if
            end do
        end if
    end do
end do

best_u = 0; best_slack = 999999; pick_e = 0
do u = 1, nv
    if (rem_need(u) == 0) cycle
    cap = 0; last_e = 0
    do k = 1, v_deg(u)
        e = v_adj_e(k, u)
        if (e_state(e) == -1) then
            v = v_adj_u(k, u)
            cap = cap + min(max_add(e), rem_need(v))
            if (last_e == 0) last_e = e
        end if
    end do
    if (cap - rem_need(u) < best_slack) then
        best_slack = cap - rem_need(u)
        best_u = u
        pick_e = last_e
    end if
end do

if (best_u == 0) then
    do e = 1, ne
        if (e_state(e) == -1) then
            e_state(e) = 0
            c_now = c_now + e_cost(1, e)
            lb_now = lb_now - min_e_cost(e)
        end if
    end do
    if (c_now < best_c) then
        found = .true.
        best_c = c_now
        best_bo = e_state + 1
    end if
    return
end if

u = loc_eu(pick_e); v = loc_ev(pick_e)
max_try = min(max_add(pick_e), rem_need(u), rem_need(v))
if (max_try == 0) then
    ntry = 1; try_ord(1) = 0
else if (max_try == 1) then
    ntry = 2
    if (e_cost(2, pick_e) <= e_cost(1, pick_e)) then
        try_ord(1) = 1; try_ord(2) = 0
    else
        try_ord(1) = 0; try_ord(2) = 1
    end if
else
    ntry = 3
    try_ord(1) = 2; try_ord(2) = 1; try_ord(3) = 0
    if (e_cost(try_ord(2)+1,pick_e) < e_cost(try_ord(1)+1,pick_e)) then
        k = try_ord(1); try_ord(1) = try_ord(2); try_ord(2) = k
    end if
    if (e_cost(try_ord(3)+1,pick_e) < e_cost(try_ord(2)+1,pick_e)) then
        k = try_ord(2); try_ord(2) = try_ord(3); try_ord(3) = k
    end if
    if (e_cost(try_ord(2)+1,pick_e) < e_cost(try_ord(1)+1,pick_e)) then
        k = try_ord(1); try_ord(1) = try_ord(2); try_ord(2) = k
    end if
end if

do k = 1, ntry
    try_a = try_ord(k)
    e_state(pick_e) = try_a
    rem_need(u) = rem_need(u) - try_a
    rem_need(v) = rem_need(v) - try_a
    c_try = c_now + e_cost(try_a + 1, pick_e)
    call mmff94_bo_bt(nv,ne,loc_eu,loc_ev,v_deg,v_adj_e,v_adj_u,max_add, &
         e_cost,min_e_cost,rem_need,e_state,c_try,lb_now-min_e_cost(pick_e), &
         found,best_c,best_bo,nodes)
    rem_need(u) = rem_need(u) + try_a
    rem_need(v) = rem_need(v) + try_a
    e_state(pick_e) = -1
end do
end subroutine


!!---- Polynomial-time Edmonds Blossom matching solver for large conjugated
!!     islands (nv > 22, e.g., C60, large PAHs, COFs, graphene supercells).
!!     Sorts adjacency by geometric double-bond preference and checks low-cost
!!     ionizable alternate states so charged large frameworks also solve cleanly.
subroutine mmff94_solve_large_island(nv,ne,loc_z,loc_eu,loc_ev,e_cost,max_add, &
           nr_loc,rlen_loc,ratms_loc,maxst,nst,st_need,st_q,st_cost,qmin,qmax, &
           has_sol,best_cost,best_fchg,best_bo)
implicit none
integer,intent(in) :: nv,ne,loc_z(nv),loc_eu(ne),loc_ev(ne),max_add(ne),nr_loc,rlen_loc(*),ratms_loc(6,*),maxst
integer,intent(in) :: nst(nv),st_need(maxst,nv),st_q(maxst,nv)
real*8,intent(in) :: e_cost(3,ne),st_cost(maxst,nv)
integer,intent(in) :: qmin,qmax
logical,intent(out) :: has_sol(qmin:qmax)
real*8,intent(out) :: best_cost(qmin:qmax)
integer,intent(out) :: best_fchg(nv,qmin:qmax),best_bo(ne,qmin:qmax)

integer :: i,j,k,a,b,e,u,v,n_alt,alt_v(12),alt_s(12),q_base
integer,allocatable :: n_need(:),f_q(:),bo(:)
real*8 :: base_c,alt_c(12),tmp_c
logical :: ok_perf

allocate(n_need(nv), f_q(nv), bo(max(1,ne)))

! Base primary state
q_base = 0
base_c = 0.0D0
do i = 1, nv
    n_need(i) = st_need(1, i)
    f_q(i) = st_q(1, i)
    q_base = q_base + f_q(i)
    base_c = base_c + st_cost(1, i)
end do

call run_blossom_candidate(q_base, base_c, ok_perf)

! Collect up to 12 lowest-cost alternate states (e.g. carboxylate O-, iminium N+, etc.)
n_alt = 0
do i = 1, nv
    do k = 2, nst(i)
        if (st_cost(k, i) > 3.5D0) cycle
        if (n_alt < 12) then
            n_alt = n_alt + 1
            alt_v(n_alt) = i; alt_s(n_alt) = k; alt_c(n_alt) = st_cost(k, i) - st_cost(1, i)
        else
            j = maxloc(alt_c(1:12), dim=1)
            if (st_cost(k, i) - st_cost(1, i) < alt_c(j)) then
                alt_v(j) = i; alt_s(j) = k; alt_c(j) = st_cost(k, i) - st_cost(1, i)
            end if
        end if
    end do
end do
! Sort alternate candidates by incremental cost ascending
do i = 2, n_alt
    u = alt_v(i); v = alt_s(i); tmp_c = alt_c(i)
    j = i - 1
    do while (j >= 1)
        if (alt_c(j) <= tmp_c) exit
        alt_v(j+1) = alt_v(j); alt_s(j+1) = alt_s(j); alt_c(j+1) = alt_c(j)
        j = j - 1
    end do
    alt_v(j+1) = u; alt_s(j+1) = v; alt_c(j+1) = tmp_c
end do

! Try 1-site charge/state perturbations when needed for qmin..qmax or imperfect base match
if (n_alt > 0 .and. ((.not. ok_perf) .or. qmin < q_base .or. qmax > q_base)) then
    do a = 1, n_alt
        u = alt_v(a); k = alt_s(a)
        n_need(u) = st_need(k, u)
        f_q(u) = st_q(k, u)
        call run_blossom_candidate(q_base + (st_q(k, u) - st_q(1, u)), base_c + alt_c(a), ok_perf)
        n_need(u) = st_need(1, u)
        f_q(u) = st_q(1, u)
    end do
    ! Try 2-site perturbations (up to top 8 sites) for +-2 or zwitterionic large sheets
    do a = 1, min(n_alt, 8)
        u = alt_v(a); i = alt_s(a)
        do b = a + 1, min(n_alt, 8)
            v = alt_v(b); j = alt_s(b)
            if (u == v) cycle
            n_need(u) = st_need(i, u); f_q(u) = st_q(i, u)
            n_need(v) = st_need(j, v); f_q(v) = st_q(j, v)
            call run_blossom_candidate(q_base + (st_q(i,u)-st_q(1,u)) + (st_q(j,v)-st_q(1,v)), &
                                       base_c + alt_c(a) + alt_c(b), ok_perf)
            n_need(u) = st_need(1, u); f_q(u) = st_q(1, u)
            n_need(v) = st_need(1, v); f_q(v) = st_q(1, v)
        end do
    end do
end if

deallocate(n_need, f_q, bo)

contains
    subroutine run_blossom_candidate(q_cur, c_state, is_perfect)
    integer,intent(in) :: q_cur
    real*8,intent(in) :: c_state
    logical,intent(out) :: is_perfect
    integer :: ii,ee,uu,vv,aa,bb,ia,ib,nslots,nmatch,deg_s,jj,kk,tmp_id,ir,re(6),rv(6)
    integer,allocatable :: s_of_v(:),slot_v(:),nadj_s(:),adj_s(:,:),match_s(:),deg_act(:)
    real*8,allocatable :: adj_w(:,:)
    logical,allocatable :: has_term_act(:)
    real*8 :: w_e,tot_c,tmp_w,c_k1,c_k2
    logical :: can_clar

    is_perfect = .false.
    if (q_cur < qmin .or. q_cur > qmax) return
    if (has_sol(q_cur) .and. c_state >= best_cost(q_cur) - 1.0D-6) return

    allocate(s_of_v(nv), slot_v(max(1, 4*nv)))
    nslots = 0
    s_of_v = 0
    do ii = 1, nv
        if (n_need(ii) > 0) then
            s_of_v(ii) = nslots + 1
            do aa = 1, n_need(ii)
                nslots = nslots + 1
                slot_v(nslots) = ii
            end do
        end if
    end do

    if (nslots == 0) then
        tot_c = c_state
        do ee = 1, ne
            tot_c = tot_c + e_cost(1, ee)
        end do
        is_perfect = .true.
        if ((.not. has_sol(q_cur)) .or. tot_c < best_cost(q_cur) - 1.0D-6) then
            has_sol(q_cur) = .true.
            best_cost(q_cur) = tot_c
            best_fchg(:, q_cur) = f_q(:)
            best_bo(:, q_cur) = 1
        end if
        deallocate(s_of_v, slot_v)
        return
    end if

    allocate(nadj_s(nslots), adj_s(16, nslots), adj_w(16, nslots), match_s(nslots))
    nadj_s = 0
    do ee = 1, ne
        if (max_add(ee) <= 0) cycle
        uu = loc_eu(ee); vv = loc_ev(ee)
        if (n_need(uu) == 0 .or. n_need(vv) == 0) cycle
        w_e = e_cost(2, ee) - e_cost(1, ee)
        do aa = 0, n_need(uu) - 1
            ia = s_of_v(uu) + aa
            do bb = 0, n_need(vv) - 1
                ib = s_of_v(vv) + bb
                if (nadj_s(ia) < 16 .and. nadj_s(ib) < 16) then
                    nadj_s(ia) = nadj_s(ia) + 1
                    adj_s(nadj_s(ia), ia) = ib
                    adj_w(nadj_s(ia), ia) = w_e
                    nadj_s(ib) = nadj_s(ib) + 1
                    adj_s(nadj_s(ib), ib) = ia
                    adj_w(nadj_s(ib), ib) = w_e
                end if
            end do
        end do
    end do

    ! Sort each slot's neighbors by double-bond preference ascending
    do ia = 1, nslots
        deg_s = nadj_s(ia)
        do jj = 2, deg_s
            tmp_id = adj_s(jj, ia); tmp_w = adj_w(jj, ia)
            kk = jj - 1
            do while (kk >= 1)
                if (adj_w(kk, ia) <= tmp_w) exit
                adj_s(kk+1, ia) = adj_s(kk, ia)
                adj_w(kk+1, ia) = adj_w(kk, ia)
                kk = kk - 1
            end do
            adj_s(kk+1, ia) = tmp_id
            adj_w(kk+1, ia) = tmp_w
        end do
    end do

    ! Pre-seed Clar sextets on eligible 6-membered rings (no forced terminal double bonds)
    ! so periodic aromatic sheets (e.g., graphene, CNTs) obtain aromatic Kekule matchings.
    allocate(deg_act(nv), has_term_act(nv))
    deg_act = 0
    do ee = 1, ne
        if (max_add(ee) <= 0) cycle
        uu = loc_eu(ee); vv = loc_ev(ee)
        if (n_need(uu) > 0 .and. n_need(vv) > 0) then
            deg_act(uu) = deg_act(uu) + 1
            deg_act(vv) = deg_act(vv) + 1
        end if
    end do
    has_term_act = .false.
    do ee = 1, ne
        if (max_add(ee) <= 0) cycle
        uu = loc_eu(ee); vv = loc_ev(ee)
        if (n_need(uu) > 0 .and. n_need(vv) > 0) then
            if (deg_act(vv) == 1) has_term_act(uu) = .true.
            if (deg_act(uu) == 1) has_term_act(vv) = .true.
        end if
    end do

    match_s = 0
    do ir = 1, nr_loc
        if (rlen_loc(ir) /= 6) cycle
        can_clar = .true.
        do jj = 1, 6
            uu = ratms_loc(jj, ir)
            rv(jj) = uu
            if (n_need(uu) /= 1 .or. has_term_act(uu)) then
                can_clar = .false.; exit
            end if
            if (match_s(s_of_v(uu)) /= 0) then
                can_clar = .false.; exit
            end if
        end do
        if (.not. can_clar) cycle
        re = 0
        do jj = 1, 6
            uu = rv(jj)
            vv = rv(mod(jj, 6) + 1)
            do ee = 1, ne
                if (max_add(ee) <= 0) cycle
                if ((loc_eu(ee) == uu .and. loc_ev(ee) == vv) .or. &
                    (loc_eu(ee) == vv .and. loc_ev(ee) == uu)) then
                    re(jj) = ee; exit
                end if
            end do
            if (re(jj) == 0) then
                can_clar = .false.; exit
            end if
        end do
        if (.not. can_clar) cycle
        c_k1 = (e_cost(2,re(1))-e_cost(1,re(1))) + (e_cost(2,re(3))-e_cost(1,re(3))) + (e_cost(2,re(5))-e_cost(1,re(5)))
        c_k2 = (e_cost(2,re(2))-e_cost(1,re(2))) + (e_cost(2,re(4))-e_cost(1,re(4))) + (e_cost(2,re(6))-e_cost(1,re(6)))
        if (c_k1 <= c_k2) then
            do jj = 1, 5, 2
                ia = s_of_v(rv(jj)); ib = s_of_v(rv(jj+1))
                match_s(ia) = ib; match_s(ib) = ia
            end do
        else
            do jj = 2, 6, 2
                ia = s_of_v(rv(jj)); ib = s_of_v(rv(mod(jj,6)+1))
                match_s(ia) = ib; match_s(ib) = ia
            end do
        end if
    end do
    deallocate(deg_act, has_term_act)

    call mmff94_blossom_match(nslots, 16, nadj_s, adj_s, match_s, nmatch)

    bo = 1
    do ia = 1, nslots
        ib = match_s(ia)
        if (ib > ia) then
            uu = slot_v(ia); vv = slot_v(ib)
            do ee = 1, ne
                if ((loc_eu(ee) == uu .and. loc_ev(ee) == vv) .or. &
                    (loc_eu(ee) == vv .and. loc_ev(ee) == uu)) then
                    if (bo(ee) < 1 + max_add(ee)) bo(ee) = bo(ee) + 1
                    exit
                end if
            end do
        end if
    end do

    tot_c = c_state
    do ee = 1, ne
        tot_c = tot_c + e_cost(bo(ee), ee)
    end do
    if (nmatch * 2 < nslots) then
        tot_c = tot_c + 20.0D0 * dble(nslots - 2 * nmatch)
    else
        is_perfect = .true.
    end if

    if ((.not. has_sol(q_cur)) .or. tot_c < best_cost(q_cur) - 1.0D-6) then
        has_sol(q_cur) = .true.
        best_cost(q_cur) = tot_c
        best_fchg(:, q_cur) = f_q(:)
        best_bo(:, q_cur) = bo(:)
    end if

    deallocate(s_of_v, slot_v, nadj_s, adj_s, adj_w, match_s)
    end subroutine
end subroutine


!!---- Standard Edmonds' Blossom algorithm for maximum-cardinality matching
!!     (preserves any valid initial matching passed in match_v)
subroutine mmff94_blossom_match(n,maxdeg,nadj,adj,match_v,nmatch)
implicit none
integer,intent(in) :: n,maxdeg,nadj(n),adj(maxdeg,n)
integer,intent(inout) :: match_v(n)
integer,intent(out) :: nmatch

integer,allocatable :: p(:),base(:),q(:),used(:),blossom(:),in_q(:)
integer :: i,k,u,v,w,lca,head,tail,t,cur,nxt
logical :: is_bloss

allocate(p(n), base(n), q(n+2), used(n), blossom(n), in_q(n))

do u = 1, n
    if (match_v(u) /= 0) cycle
    do k = 1, nadj(u)
        v = adj(k, u)
        if (match_v(v) == 0) then
            match_v(u) = v; match_v(v) = u
            exit
        end if
    end do
end do

do i = 1, n
    if (match_v(i) /= 0) cycle
    p = 0; in_q = 0
    do u = 1, n
        base(u) = u
    end do
    head = 1; tail = 1; q(1) = i; in_q(i) = 1
    t = 0
    bfs_loop: do while (head <= tail)
        v = q(head); head = head + 1
        do k = 1, nadj(v)
            u = adj(k, v)
            if (base(v) == base(u) .or. match_v(v) == u) cycle
            is_bloss = (u == i)
            if ((.not. is_bloss) .and. match_v(u) /= 0) then
                if (p(match_v(u)) /= 0) is_bloss = .true.
            end if
            if (is_bloss) then
                used = 0
                cur = v
                do while (.true.)
                    cur = base(cur); used(cur) = 1
                    if (match_v(cur) == 0) exit
                    cur = p(match_v(cur))
                end do
                cur = u
                do while (.true.)
                    cur = base(cur)
                    if (used(cur) == 1) then
                        lca = cur; exit
                    end if
                    cur = p(match_v(cur))
                end do
                blossom = 0
                call mark_path(v, lca, u)
                call mark_path(u, lca, v)
                do w = 1, n
                    if (blossom(w) == 1) then
                        base(w) = lca
                        if (in_q(w) == 0) then
                            in_q(w) = 1; tail = tail + 1; q(tail) = w
                        end if
                    end if
                end do
            else if (p(u) == 0) then
                p(u) = v
                if (match_v(u) == 0) then
                    t = u
                    exit bfs_loop
                end if
                w = match_v(u)
                in_q(w) = 1; tail = tail + 1; q(tail) = w
            end if
        end do
    end do bfs_loop

    if (t /= 0) then
        cur = t
        do while (cur /= 0)
            v = p(cur)
            nxt = match_v(v)
            match_v(cur) = v
            match_v(v) = cur
            cur = nxt
        end do
    end if
end do

nmatch = 0
do i = 1, n
    if (match_v(i) > i) nmatch = nmatch + 1
end do
deallocate(p, base, q, used, blossom, in_q)
contains
    subroutine mark_path(v_in,b_lca,child_in)
    integer,intent(in) :: v_in,b_lca,child_in
    integer :: vv,cc
    vv = v_in; cc = child_in
    do while (base(vv) /= b_lca)
        blossom(base(vv)) = 1
        blossom(base(match_v(vv))) = 1
        p(vv) = cc
        cc = match_v(vv)
        vv = p(match_v(vv))
    end do
    end subroutine
end subroutine


!!---- Top-level 3D Bond-Order & Formal-Charge Perception driver (0D & PBC)
subroutine mmff94_perceive_3d(natm,eleidx,xyz_ang,chgnet_int,pbc_dim,cellv_ang, &
                              nbond,b_i,b_j,b_shift,b_len,b_long,bo_kek,fchg,warn_mask,q_nat)
implicit none
integer,intent(in) :: natm,eleidx(natm),chgnet_int,pbc_dim,nbond
real*8,intent(in) :: xyz_ang(3,natm),cellv_ang(3,3)
integer,intent(in) :: b_i(max(1,nbond)),b_j(max(1,nbond)),b_shift(3,max(1,nbond))
real*8,intent(in) :: b_len(max(1,nbond))
logical,intent(in) :: b_long(max(1,nbond))
integer,intent(out) :: bo_kek(max(1,nbond)),fchg(natm),warn_mask,q_nat

integer,parameter :: maxnb = 12, maxrlen = 32, maxst = 4
integer :: maxring,nring,max_loc_r
integer,allocatable :: nnb(:),nb_atm(:,:),nb_bnd(:,:)
real*8,allocatable :: ang_deg(:),oop_dist(:)
integer,allocatable :: ring_len(:),ring_atms(:,:)
logical,allocatable :: in_ring56(:),is_nitro_n(:),bond_locked_single(:)
integer,allocatable :: nst(:),st_need(:,:),st_q(:,:)
real*8,allocatable :: st_cost(:,:)
logical,allocatable :: is_fixed(:),is_active(:)
integer,allocatable :: comp_id(:),q_bfs(:)
integer :: ncomp,q_fixed
integer :: i,j,k,u,v,e,c,head,tail,nTermO
real*8 :: r1u,r2u,r3u,r1v,r2v,r3v,d1,d2,d3,sig,w_len
real*8,allocatable :: e_cost(:,:)
integer,allocatable :: b_maxadd(:)

integer :: q_best_nat,q_pick,nv_c,ne_c,ic_lo,ic_hi,qq,qq2
integer,allocatable :: glob2loc(:),loc_z(:),loc_deg_tot(:),loc_eu(:),loc_ev(:),loc_maxadd(:)
integer,allocatable :: loc_nst(:),loc_st_need(:,:),loc_st_q(:,:)
real*8,allocatable :: loc_st_cost(:,:),loc_ecost(:,:)
logical,allocatable :: has_s(:),amb_s(:)
real*8,allocatable :: bc_s(:)
integer,allocatable :: bf_s(:,:),bbo_s(:,:)

integer :: nr_loc
integer,allocatable :: rlen_loc(:),ratms_loc(:,:)
logical :: ring_in_isl

integer :: dp_min,dp_max
real*8,allocatable :: dp_cost(:),dp_new(:)
logical,allocatable :: dp_ok(:),dp_new_ok(:),dp_amb(:),dp_new_amb(:)
integer,allocatable :: dp_pick(:,:)
integer,allocatable :: isl_nv(:),isl_ne(:),isl_qlo(:),isl_qhi(:)
integer,allocatable :: isl_voff(:),isl_eoff(:),isl_vlist(:),isl_elist(:)
integer :: tot_isl_v,tot_isl_e
integer,allocatable :: c_qchoice(:)
logical :: exact_ok
real*8 :: best_nat_cost,c_cand

warn_mask = 0
q_nat = chgnet_int
fchg = 0
bo_kek = 1

maxring = max(512, 8 * natm)
allocate(nnb(natm), nb_atm(maxnb, natm), nb_bnd(maxnb, natm))
allocate(ang_deg(natm), oop_dist(natm))
allocate(ring_len(maxring), ring_atms(maxrlen, maxring))
allocate(in_ring56(natm), is_nitro_n(natm), bond_locked_single(max(1, nbond)))
allocate(nst(natm), st_need(maxst, natm), st_q(maxst, natm), st_cost(maxst, natm))
allocate(is_fixed(natm), is_active(natm), comp_id(natm), q_bfs(natm))

call mmff94_build_adj(natm,nbond,b_i,b_j,maxnb,nnb,nb_atm,nb_bnd)

do i = 1, natm
    select case (eleidx(i))
    case (1, 6, 7, 8, 9, 14, 15, 16, 17, 35, 53)
        continue
    case (3, 11, 12, 19, 20, 26, 29, 30)
        warn_mask = ior(warn_mask, 1)
    case default
        warn_mask = ior(warn_mask, 1)
    end select
    if ((eleidx(i) == 6 .or. eleidx(i) == 7 .or. eleidx(i) == 14 .or. eleidx(i) == 15) &
        .and. nnb(i) == 0) warn_mask = ior(warn_mask, 2)
    if (eleidx(i) == 6 .and. nnb(i) == 1) then
        v = nb_atm(1, i)
        if (eleidx(v) /= 7 .and. eleidx(v) /= 8) warn_mask = ior(warn_mask, 2)
    end if
end do

! Step 2: Local 3D geometry (PBC-aware) & finite molecular rings
call mmff94_local_geom(natm,xyz_ang,pbc_dim,cellv_ang,nbond,b_i,b_j,b_shift,b_long, &
                       maxnb,nnb,nb_atm,nb_bnd,ang_deg,oop_dist)
call mmff94_find_rings(natm,nbond,b_i,b_j,b_shift,b_long,maxnb,nnb,nb_atm,nb_bnd, &
                       maxring,maxrlen,nring,ring_len,ring_atms)
in_ring56 = .false.
do i = 1, nring
    if (ring_len(i) == 5 .or. ring_len(i) == 6) then
        do j = 1, ring_len(i)
            in_ring56(ring_atms(j, i)) = .true.
        end do
    end if
end do

! Detect nitro/nitrate N atoms (d=3, >=2 terminal O) and lock their single R-N bond
! when d(R-N) > 1.36 A (prevents non-physical aci-nitro C=N+(O-)2 and decouples -NO2)
is_nitro_n = .false.
do i = 1, natm
    if (eleidx(i) == 7 .and. nnb(i) == 3) then
        nTermO = 0
        do k = 1, 3
            v = nb_atm(k, i)
            if (eleidx(v) == 8 .and. nnb(v) == 1) nTermO = nTermO + 1
        end do
        if (nTermO >= 2) is_nitro_n(i) = .true.
    end if
end do

! Step 3: Per-bond 3D geometric length costs and max extra bond order
allocate(e_cost(3, max(1, nbond)), b_maxadd(max(1, nbond)))
e_cost = 0.0D0
b_maxadd = 1
bond_locked_single = .false.
sig = 0.12D0
do e = 1, nbond
    u = b_i(e); v = b_j(e)
    call mmff94_covrad(eleidx(u), r1u, r2u, r3u)
    call mmff94_covrad(eleidx(v), r1v, r2v, r3v)
    d1 = r1u + r1v; d2 = r2u + r2v; d3 = r3u + r3v
    e_cost(1, e) = ((b_len(e) - d1) / sig)**2
    e_cost(2, e) = ((b_len(e) - d2) / sig)**2
    e_cost(3, e) = ((b_len(e) - d3) / sig)**2
    c_cand = min(e_cost(1, e), e_cost(2, e), e_cost(3, e))
    if (b_long(e)) then
        w_len = 0.15D0
    else
        w_len = 0.35D0
    end if
    e_cost(1:3, e) = w_len * (e_cost(1:3, e) - c_cand)

    if ((eleidx(u) == 6 .or. eleidx(u) == 7 .or. eleidx(u) == 8) .and. &
        (eleidx(v) == 6 .or. eleidx(v) == 7 .or. eleidx(v) == 8)) then
        b_maxadd(e) = 2
    else
        b_maxadd(e) = 1
    end if
    ! Lock single R-NO2 bond when R is not terminal O and d(R-N) > 1.36 A
    if (is_nitro_n(u) .and. (.not. (eleidx(v) == 8 .and. nnb(v) == 1)) .and. b_len(e) > 1.36D0) then
        b_maxadd(e) = 0; bond_locked_single(e) = .true.
    else if (is_nitro_n(v) .and. (.not. (eleidx(u) == 8 .and. nnb(u) == 1)) .and. b_len(e) > 1.36D0) then
        b_maxadd(e) = 0; bond_locked_single(e) = .true.
    end if
    ! Also lock single C-S bond to 4-coord sulfone/sulfonamide/sulfonate when d(C-S) > 1.74 A
    if ((eleidx(u) == 16 .and. nnb(u) == 4 .and. eleidx(v) == 6 .and. b_len(e) > 1.74D0) .or. &
        (eleidx(v) == 16 .and. nnb(v) == 4 .and. eleidx(u) == 6 .and. b_len(e) > 1.74D0)) then
        b_maxadd(e) = 0; bond_locked_single(e) = .true.
    end if
end do

! Step 4: Enumerate allowed states per atom
do i = 1, natm
    call mmff94_atom_states(i,natm,eleidx,maxnb,nnb,nb_atm,nb_bnd,b_len, &
         ang_deg,oop_dist,in_ring56,maxst,nst(i),st_need(:,i),st_q(:,i),st_cost(:,i))
end do

is_fixed = .false.
q_fixed = 0
do i = 1, natm
    if (nst(i) == 1 .and. st_need(1, i) == 0) then
        is_fixed(i) = .true.
        fchg(i) = st_q(1, i)
        q_fixed = q_fixed + fchg(i)
    end if
end do

! Partition active atoms into connected islands ONLY across non-locked edges!
is_active = (.not. is_fixed)
comp_id = 0
ncomp = 0
do i = 1, natm
    if (.not. is_active(i) .or. comp_id(i) /= 0) cycle
    ncomp = ncomp + 1
    head = 1; tail = 1; q_bfs(1) = i; comp_id(i) = ncomp
    do while (head <= tail)
        u = q_bfs(head); head = head + 1
        do k = 1, nnb(u)
            e = nb_bnd(k, u)
            if (bond_locked_single(e)) cycle
            v = nb_atm(k, u)
            if (is_active(v) .and. comp_id(v) == 0) then
                comp_id(v) = ncomp
                tail = tail + 1
                q_bfs(tail) = v
            end if
        end do
    end do
end do

if (ncomp == 0) then
    q_nat = q_fixed
    if (q_nat /= chgnet_int) warn_mask = ior(warn_mask, 4)
    deallocate(nnb,nb_atm,nb_bnd,ang_deg,oop_dist,ring_len,ring_atms)
    deallocate(in_ring56,is_nitro_n,bond_locked_single,nst,st_need,st_q,st_cost)
    deallocate(is_fixed,is_active,comp_id,q_bfs,e_cost,b_maxadd)
    return
end if

max_loc_r = max(64, nring)
allocate(rlen_loc(max_loc_r), ratms_loc(6, max_loc_r))
allocate(isl_nv(ncomp), isl_ne(ncomp), isl_qlo(ncomp), isl_qhi(ncomp))
allocate(isl_voff(ncomp+1), isl_eoff(ncomp+1))
allocate(glob2loc(natm))

isl_nv = 0; isl_ne = 0
do i = 1, natm
    if (comp_id(i) > 0) isl_nv(comp_id(i)) = isl_nv(comp_id(i)) + 1
end do
do e = 1, nbond
    if (bond_locked_single(e)) cycle
    c = comp_id(b_i(e))
    if (c > 0 .and. comp_id(b_j(e)) == c) isl_ne(c) = isl_ne(c) + 1
end do

isl_voff(1) = 1; isl_eoff(1) = 1
do c = 1, ncomp
    isl_voff(c+1) = isl_voff(c) + isl_nv(c)
    isl_eoff(c+1) = isl_eoff(c) + isl_ne(c)
end do
tot_isl_v = isl_voff(ncomp+1) - 1
tot_isl_e = isl_eoff(ncomp+1) - 1
allocate(isl_vlist(max(1,tot_isl_v)), isl_elist(max(1,tot_isl_e)))
isl_nv = 0; isl_ne = 0
do i = 1, natm
    c = comp_id(i)
    if (c > 0) then
        isl_vlist(isl_voff(c) + isl_nv(c)) = i
        isl_nv(c) = isl_nv(c) + 1
    end if
end do
do e = 1, nbond
    if (bond_locked_single(e)) cycle
    c = comp_id(b_i(e))
    if (c > 0 .and. comp_id(b_j(e)) == c) then
        isl_elist(isl_eoff(c) + isl_ne(c)) = e
        isl_ne(c) = isl_ne(c) + 1
    end if
end do

! Global DP range (dynamically includes q_fixed and chgnet_int even for charged supercells)
dp_min = q_fixed; dp_max = q_fixed
do c = 1, ncomp
    ic_lo = 0; ic_hi = 0
    do k = 0, isl_nv(c) - 1
        i = isl_vlist(isl_voff(c) + k)
        ic_lo = ic_lo + minval(st_q(1:nst(i), i))
        ic_hi = ic_hi + maxval(st_q(1:nst(i), i))
    end do
    ic_lo = max(ic_lo, -max(6, min(isl_nv(c), 24)))
    ic_hi = min(ic_hi,  max(6, min(isl_nv(c), 24)))
    isl_qlo(c) = ic_lo; isl_qhi(c) = ic_hi
    dp_min = min(dp_min, dp_min + ic_lo)
    dp_max = max(dp_max, dp_max + ic_hi)
end do
dp_min = max(dp_min, min(-32, chgnet_int - 8, q_fixed - 8))
dp_max = min(dp_max, max( 32, chgnet_int + 8, q_fixed + 8))
if (q_fixed < dp_min) dp_min = q_fixed
if (q_fixed > dp_max) dp_max = q_fixed

allocate(dp_cost(dp_min:dp_max), dp_new(dp_min:dp_max))
allocate(dp_ok(dp_min:dp_max), dp_new_ok(dp_min:dp_max))
allocate(dp_amb(dp_min:dp_max), dp_new_amb(dp_min:dp_max))
allocate(dp_pick(ncomp, dp_min:dp_max))
dp_cost = 1.0D30; dp_ok = .false.; dp_amb = .false.; dp_pick = 0
dp_cost(q_fixed) = 0.0D0
dp_ok(q_fixed) = .true.

allocate(c_qchoice(ncomp))
do c = 1, ncomp
    nv_c = isl_nv(c); ne_c = isl_ne(c)
    ic_lo = isl_qlo(c); ic_hi = isl_qhi(c)
    allocate(loc_z(nv_c), loc_deg_tot(nv_c), loc_eu(max(1,ne_c)), loc_ev(max(1,ne_c)), loc_maxadd(max(1,ne_c)))
    allocate(loc_nst(nv_c), loc_st_need(maxst,nv_c), loc_st_q(maxst,nv_c), loc_st_cost(maxst,nv_c))
    allocate(loc_ecost(3, max(1,ne_c)))
    allocate(has_s(ic_lo:ic_hi), amb_s(ic_lo:ic_hi), bc_s(ic_lo:ic_hi))
    allocate(bf_s(nv_c, ic_lo:ic_hi), bbo_s(max(1,ne_c), ic_lo:ic_hi))

    glob2loc = 0
    do k = 1, nv_c
        i = isl_vlist(isl_voff(c) + k - 1)
        glob2loc(i) = k
        loc_z(k) = eleidx(i)
        loc_deg_tot(k) = nnb(i)
        loc_nst(k) = nst(i)
        loc_st_need(:, k) = st_need(:, i)
        loc_st_q(:, k) = st_q(:, i)
        loc_st_cost(:, k) = st_cost(:, i)
    end do
    do k = 1, ne_c
        e = isl_elist(isl_eoff(c) + k - 1)
        loc_eu(k) = glob2loc(b_i(e))
        loc_ev(k) = glob2loc(b_j(e))
        loc_ecost(:, k) = e_cost(:, e)
        loc_maxadd(k) = b_maxadd(e)
    end do

    ! Collect 5- and 6-membered rings completely contained in this island
    nr_loc = 0
    do i = 1, nring
        if (ring_len(i) /= 5 .and. ring_len(i) /= 6) cycle
        ring_in_isl = .true.
        do j = 1, ring_len(i)
            if (glob2loc(ring_atms(j, i)) == 0) then
                ring_in_isl = .false.; exit
            end if
        end do
        if (ring_in_isl .and. nr_loc < max_loc_r) then
            nr_loc = nr_loc + 1
            rlen_loc(nr_loc) = ring_len(i)
            do j = 1, ring_len(i)
                ratms_loc(j, nr_loc) = glob2loc(ring_atms(j, i))
            end do
        end if
    end do

    call mmff94_solve_island(nv_c,ne_c,loc_z,loc_deg_tot,loc_eu,loc_ev,loc_ecost,loc_maxadd, &
         nr_loc,rlen_loc,ratms_loc,maxst,loc_nst,loc_st_need,loc_st_q,loc_st_cost, &
         ic_lo,ic_hi,has_s,bc_s,bf_s,bbo_s,amb_s)

    if (.not. any(has_s)) then
        warn_mask = ior(warn_mask, 8)
        qq = sum(loc_st_q(1, 1:nv_c))
        qq = max(ic_lo, min(ic_hi, qq))
        has_s(qq) = .true.
        bc_s(qq) = 50.0D0
        bf_s(:, qq) = loc_st_q(1, 1:nv_c)
        bbo_s(:, qq) = 1
    end if

    dp_new = 1.0D30; dp_new_ok = .false.; dp_new_amb = .false.
    do qq = dp_min, dp_max
        if (.not. dp_ok(qq)) cycle
        do qq2 = ic_lo, ic_hi
            if (.not. has_s(qq2)) cycle
            if (qq + qq2 < dp_min .or. qq + qq2 > dp_max) cycle
            c_cand = dp_cost(qq) + bc_s(qq2)
            if (.not. dp_new_ok(qq+qq2)) then
                dp_new_ok(qq+qq2) = .true.
                dp_new(qq+qq2) = c_cand
                dp_pick(c, qq+qq2) = qq2
                dp_new_amb(qq+qq2) = dp_amb(qq) .or. amb_s(qq2)
            else if (c_cand < dp_new(qq+qq2) - 1.0D-6) then
                if (dp_new(qq+qq2) - c_cand < 0.8D0) then
                    dp_new_amb(qq+qq2) = .true.
                else
                    dp_new_amb(qq+qq2) = dp_amb(qq) .or. amb_s(qq2)
                end if
                dp_new(qq+qq2) = c_cand
                dp_pick(c, qq+qq2) = qq2
            else if (c_cand - dp_new(qq+qq2) < 0.8D0) then
                dp_new_amb(qq+qq2) = .true.
            end if
        end do
    end do
    dp_cost = dp_new; dp_ok = dp_new_ok; dp_amb = dp_new_amb

    deallocate(loc_z,loc_deg_tot,loc_eu,loc_ev,loc_maxadd)
    deallocate(loc_nst,loc_st_need,loc_st_q,loc_st_cost,loc_ecost)
    deallocate(has_s,amb_s,bc_s,bf_s,bbo_s)
end do

best_nat_cost = 1.0D30
q_best_nat = chgnet_int
do qq = dp_min, dp_max
    if (dp_ok(qq) .and. dp_cost(qq) < best_nat_cost) then
        best_nat_cost = dp_cost(qq)
        q_best_nat = qq
    end if
end do
q_nat = q_best_nat

exact_ok = .false.
if (chgnet_int >= dp_min .and. chgnet_int <= dp_max) then
    if (dp_ok(chgnet_int)) exact_ok = .true.
end if

if (exact_ok) then
    q_pick = chgnet_int
    if (q_best_nat /= chgnet_int .and. (dp_cost(chgnet_int) - best_nat_cost) > 3.5D0) then
        warn_mask = ior(warn_mask, 4)
    end if
    if (dp_amb(q_pick)) warn_mask = ior(warn_mask, 16)
else
    warn_mask = ior(warn_mask, 8)
    q_pick = q_best_nat
    c_cand = 1.0D30
    do qq = dp_min, dp_max
        if (dp_ok(qq)) then
            if (abs(qq - chgnet_int) < nint(c_cand) .or. &
                (abs(qq - chgnet_int) == nint(c_cand) .and. dp_cost(qq) < dp_cost(q_pick))) then
                c_cand = dble(abs(qq - chgnet_int))
                q_pick = qq
            end if
        end if
    end do
end if

qq = q_pick
do c = ncomp, 1, -1
    c_qchoice(c) = dp_pick(c, qq)
    qq = qq - c_qchoice(c)
end do

! Pass 2: Recover exact (fchg, bo_kek) for each island
do c = 1, ncomp
    nv_c = isl_nv(c); ne_c = isl_ne(c)
    qq2 = c_qchoice(c)
    allocate(loc_z(nv_c), loc_deg_tot(nv_c), loc_eu(max(1,ne_c)), loc_ev(max(1,ne_c)), loc_maxadd(max(1,ne_c)))
    allocate(loc_nst(nv_c), loc_st_need(maxst,nv_c), loc_st_q(maxst,nv_c), loc_st_cost(maxst,nv_c))
    allocate(loc_ecost(3, max(1,ne_c)))
    allocate(has_s(qq2:qq2), amb_s(qq2:qq2), bc_s(qq2:qq2))
    allocate(bf_s(nv_c, qq2:qq2), bbo_s(max(1,ne_c), qq2:qq2))

    glob2loc = 0
    do k = 1, nv_c
        i = isl_vlist(isl_voff(c) + k - 1)
        glob2loc(i) = k
        loc_z(k) = eleidx(i)
        loc_deg_tot(k) = nnb(i)
        loc_nst(k) = nst(i)
        loc_st_need(:, k) = st_need(:, i)
        loc_st_q(:, k) = st_q(:, i)
        loc_st_cost(:, k) = st_cost(:, i)
    end do
    do k = 1, ne_c
        e = isl_elist(isl_eoff(c) + k - 1)
        loc_eu(k) = glob2loc(b_i(e))
        loc_ev(k) = glob2loc(b_j(e))
        loc_ecost(:, k) = e_cost(:, e)
        loc_maxadd(k) = b_maxadd(e)
    end do

    nr_loc = 0
    do i = 1, nring
        if (ring_len(i) /= 5 .and. ring_len(i) /= 6) cycle
        ring_in_isl = .true.
        do j = 1, ring_len(i)
            if (glob2loc(ring_atms(j, i)) == 0) then
                ring_in_isl = .false.; exit
            end if
        end do
        if (ring_in_isl .and. nr_loc < max_loc_r) then
            nr_loc = nr_loc + 1
            rlen_loc(nr_loc) = ring_len(i)
            do j = 1, ring_len(i)
                ratms_loc(j, nr_loc) = glob2loc(ring_atms(j, i))
            end do
        end if
    end do

    call mmff94_solve_island(nv_c,ne_c,loc_z,loc_deg_tot,loc_eu,loc_ev,loc_ecost,loc_maxadd, &
         nr_loc,rlen_loc,ratms_loc,maxst,loc_nst,loc_st_need,loc_st_q,loc_st_cost, &
         qq2,qq2,has_s,bc_s,bf_s,bbo_s,amb_s)

    if (has_s(qq2)) then
        do k = 1, nv_c
            fchg(isl_vlist(isl_voff(c) + k - 1)) = bf_s(k, qq2)
        end do
        do k = 1, ne_c
            bo_kek(isl_elist(isl_eoff(c) + k - 1)) = bbo_s(k, qq2)
        end do
    else
        do k = 1, nv_c
            fchg(isl_vlist(isl_voff(c) + k - 1)) = loc_st_q(1, k)
        end do
    end if

    deallocate(loc_z,loc_deg_tot,loc_eu,loc_ev,loc_maxadd)
    deallocate(loc_nst,loc_st_need,loc_st_q,loc_st_cost,loc_ecost)
    deallocate(has_s,amb_s,bc_s,bf_s,bbo_s)
end do

deallocate(nnb,nb_atm,nb_bnd,ang_deg,oop_dist,ring_len,ring_atms,rlen_loc,ratms_loc)
deallocate(in_ring56,is_nitro_n,bond_locked_single,nst,st_need,st_q,st_cost)
deallocate(is_fixed,is_active,comp_id,q_bfs)
deallocate(e_cost,b_maxadd,isl_nv,isl_ne,isl_qlo,isl_qhi,isl_voff,isl_eoff,isl_vlist,isl_elist)
deallocate(glob2loc,dp_cost,dp_new,dp_ok,dp_new_ok,dp_amb,dp_new_amb,dp_pick,c_qchoice)
end subroutine


!!==============================================================================
!! Native AM1-BCC and ABCG2 Atomic Charges (0D isolated molecules & ions)
!!
!! Uses the native AM1 NDDO SCF engine in semiempirical.f90 (am1_scf_core) to compute
!! single-point AM1 NDDO Mulliken/Coulson charges at the input geometry,
!! reuses Multiwfn's 3D topology/Kekule/ring perception engine, applies either
!! the classic Jakalian et al. (2002) AM1-BCC rules/table (BCCPARM.DAT) or the
!! full AmberTools 26 ABCG2 rules/table (ATOMTYPE_ABCG2.DEF, BCCPARM_ABCG2.DAT;
!! He et al., J. Chem. Phys., 153, 114502, 2020), and optionally averages
!! topologically equivalent atoms.
!!
!! Pure computational cores (calcAM1BCC_core, calcAM1BCC_engine, and helpers)
!! are Fortran 2008 compliant and shared by menu option 29 (AM1BCC), menu
!! option 30 (ABCG2), and TRIPOS .mol2 export (outmol2).
!!==============================================================================


!!---- Interactive Multiwfn interface for menu option 29: AM1-BCC atomic charge.
subroutine AM1BCC
implicit none
call am1bcc_ui(1)
end subroutine


!!---- Interactive Multiwfn interface for menu option 30: ABCG2 atomic charge.
subroutine ABCG2
implicit none
call am1bcc_ui(2)
end subroutine


!!---- Shared interactive Multiwfn interface for AM1-BCC (ibcc_ver=1, option 29)
!!     and ABCG2 / AM1-BCC-GAFF2 (ibcc_ver=2, option 30).
subroutine am1bcc_ui(ibcc_ver)
use defvar
use util
implicit none
integer,intent(in) :: ibcc_ver

integer,allocatable :: eleidx(:), fchg_int(:), bcc_tid(:), equiv_grp(:)
real*8,allocatable :: xyz_bohr(:,:), q_am1(:), q_bcc_shift(:)
real*8,allocatable :: q_bcc_raw(:), q_bcc(:)
real*8 :: dipvec(3)
integer :: maxbond, nbond, chgnet_int, mult_int, mult_def, q_nat, warn_mask
integer :: n_missing_bcc, niter_scf, ierr, isel, iatm, k, ieqv, idetail, conn_dim
integer :: ng_max, g, nmem
integer,allocatable :: b_i(:), b_j(:), bo_kek(:), bcc_btype(:)
real*8,allocatable :: bcc_bval(:)
logical :: use_conn_in, scf_conv, mult_user
integer*2 :: dummy_conn(1, 1)
real*8 :: tmpchg, dipnorm, e_elec, e_core, e_tot
character(len=2) :: bcc_tname(0:62)
character(len=12) :: bt_str
character(len=10) :: mname
character(len=28) :: str_etot

if (ibcc_ver == 2) then
    mname = "ABCG2"
else
    mname = "AM1-BCC"
end if

if (ifPBC /= 0) then
    write(*,"(a)") " Error: "//trim(mname)//" currently does not support periodic systems!"
    write(*,*) "Press ENTER button to return"
    read(*,*)
    return
end if

write(*,*)
if (ibcc_ver == 2) then
    write(*,"(a)") " Citation of ABCG2 method: X. He, V. H. Man, W. Yang, T.-S. Lee, J. Wang, &
    &J. Chem. Phys., 153, 114502 (2020) (AmberTools 26 parameter set)"
else
    write(*,"(a)") " Citation of AM1-BCC method: A. Jakalian, B. L. Bush, D. B. Jack, C. I. Bayly, &
    &J. Comput. Chem., 21, 132-146 (2000); A. Jakalian, D. B. Jack, C. I. Bayly, &
    &J. Comput. Chem., 23, 1623-1641 (2002)"
end if
write(*,"(a)") " Supported BCC elements: H, C, N, O, F, Si, P, S, Cl, Br, I (extended AM1 s/sp &
&elements are also supported in SCF with BCC=0 for unparameterized bonds)"

! Determine default net charge from loaded file information if available
if (loadcharge /= -99) then
    chgnet_int = loadcharge
else if (nelec > 0.0D0) then
    tmpchg = sum(a(:)%charge) - nelec
    chgnet_int = nint(tmpchg)
else
    chgnet_int = 0
end if

allocate(eleidx(ncenter), fchg_int(ncenter), bcc_tid(ncenter), equiv_grp(ncenter))
allocate(xyz_bohr(3, ncenter), q_am1(ncenter), q_bcc_shift(ncenter), q_bcc_raw(ncenter), q_bcc(ncenter))
do iatm = 1, ncenter
    eleidx(iatm) = a(iatm)%index
    xyz_bohr(1, iatm) = a(iatm)%x
    xyz_bohr(2, iatm) = a(iatm)%y
    xyz_bohr(3, iatm) = a(iatm)%z
end do
dummy_conn = 0_2

! Determine default spin multiplicity from loadmulti (if parity-consistent) or valence parity
call am1bcc_default_mult(ncenter, eleidx, chgnet_int, mult_def)
if (loadmulti > 0 .and. mod(loadmulti - mult_def, 2) == 0) then
    mult_int = loadmulti
else
    mult_int = mult_def
end if
mult_user = .false.
ieqv = 1
idetail = 0

AM1BCCcyc: do while (.true.)
    write(*,*)
    call menutitle(trim(mname)//" atomic charges", 10, 1)
    write(*,*) "-1 Return"
    write(*,"(a)") "  0 Start "//trim(mname)//" charge calculation"
    write(*,"(a,i5)") "  1 Set net charge of system, current:", chgnet_int
    write(*,"(a,i5)") "  2 Set spin multiplicity (2S+1), current:", mult_int
    if (ieqv == 1) then
        write(*,*) " 3 Toggle topological charge equivalencing, current: Yes"
    else
        write(*,*) " 3 Toggle topological charge equivalencing, current: No"
    end if
    if (idetail == 0) then
        write(*,*) " 4 Toggle printing SCF log and BCC atom/bond details, current: No"
    else
        write(*,*) " 4 Toggle printing SCF log and BCC atom/bond details, current: Yes"
    end if
    read(*,*) isel

    if (isel == -1) then
        exit AM1BCCcyc
    else if (isel == 1) then
        write(*,*) "Input integer net charge of the system, e.g. 0, -1, or 1"
        read(*,*) chgnet_int
        call am1bcc_default_mult(ncenter, eleidx, chgnet_int, mult_def)
        if (.not. mult_user .or. mod(mult_int - mult_def, 2) /= 0) then
            mult_int = mult_def
        end if
    else if (isel == 2) then
        write(*,*) "Input integer spin multiplicity (2S+1), e.g. 1 (singlet), 2 (doublet), 3 (triplet)"
        read(*,*) mult_int
        if (mult_int < 1) mult_int = 1
        mult_user = .true.
    else if (isel == 3) then
        ieqv = 1 - ieqv
    else if (isel == 4) then
        idetail = 1 - idetail
    else if (isel == 0) then
        maxbond = max(64, 8 * ncenter)
        allocate(b_i(maxbond), b_j(maxbond), bo_kek(maxbond), bcc_btype(maxbond), bcc_bval(maxbond))

        use_conn_in = (allocated(connmat) .and. (ifiletype == 11 .or. ifiletype == 13))

        write(*,"(a)") " Running AM1 SCF and computing "//trim(mname)//" charges..."
        if (use_conn_in) then
            conn_dim = ncenter
            call calcAM1BCC_engine(ibcc_ver, ncenter, eleidx, xyz_bohr, chgnet_int, mult_int, (ieqv == 1), (idetail == 1), &
                 .true., conn_dim, connmat, maxbond, &
                 nbond, b_i, b_j, bo_kek, fchg_int, bcc_tid, bcc_tname, bcc_btype, bcc_bval, &
                 q_am1, q_bcc_shift, q_bcc_raw, q_bcc, equiv_grp, &
                 e_elec, e_core, e_tot, niter_scf, scf_conv, warn_mask, q_nat, n_missing_bcc, ierr)
        else
            conn_dim = 1
            call calcAM1BCC_engine(ibcc_ver, ncenter, eleidx, xyz_bohr, chgnet_int, mult_int, (ieqv == 1), (idetail == 1), &
                 .false., conn_dim, dummy_conn, maxbond, &
                 nbond, b_i, b_j, bo_kek, fchg_int, bcc_tid, bcc_tname, bcc_btype, bcc_bval, &
                 q_am1, q_bcc_shift, q_bcc_raw, q_bcc, equiv_grp, &
                 e_elec, e_core, e_tot, niter_scf, scf_conv, warn_mask, q_nat, n_missing_bcc, ierr)
        end if

        if (ierr == 1) then
            write(*,*) "Error: System contains element(s) not supported by the native AM1 NDDO parameterization!"
            deallocate(b_i, b_j, bo_kek, bcc_btype, bcc_bval)
            cycle AM1BCCcyc
        else if (ierr == 2) then
            write(*,*) "Error: Invalid total electron count or inconsistent net charge / spin multiplicity!"
            deallocate(b_i, b_j, bo_kek, bcc_btype, bcc_bval)
            cycle AM1BCCcyc
        else if (ierr == 3) then
            write(*,*) "Error: Overlapping atoms detected (interatomic distance < 0.25 Angstrom)!"
            deallocate(b_i, b_j, bo_kek, bcc_btype, bcc_bval)
            cycle AM1BCCcyc
        else if (ierr == 4) then
            write(*,*) "Error: Perceived number of bonds exceeded internal buffer!"
            deallocate(b_i, b_j, bo_kek, bcc_btype, bcc_bval)
            cycle AM1BCCcyc
        else if (ierr == 5) then
            write(*,*) "Error: Fock matrix diagonalization failed during AM1 SCF!"
            deallocate(b_i, b_j, bo_kek, bcc_btype, bcc_bval)
            cycle AM1BCCcyc
        else if (ierr == 6) then
            write(*,*) "Error: Insufficient memory to perform AM1 SCF for this system size!"
            deallocate(b_i, b_j, bo_kek, bcc_btype, bcc_bval)
            cycle AM1BCCcyc
        end if

        call am1bcc_print_warnings_ver(ibcc_ver, ncenter, mult_int, chgnet_int, q_nat, warn_mask, scf_conv, n_missing_bcc)

        if (idetail == 1 .and. nbond > 0) then
            write(*,"(/,' Perceived ',a,' bonds (total: ',i0,'):')") trim(mname), nbond
            write(*,"(a7,a15,3x,a15,3x,a12,a11)") "Bond", "Atom I (type)", "Atom J (type)", "BCC_bt      ", "BCC(I->J)"
            do k = 1, nbond
                select case (bcc_btype(k))
                case (1); bt_str = "01 (single) "
                case (2); bt_str = "02 (double) "
                case (3); bt_str = "03 (triple) "
                case (6); bt_str = "06 (dative) "
                case (7); bt_str = "07 (ar-sgl) "
                case (8); bt_str = "08 (ar-dbl) "
                case (9); bt_str = "09 (deloc)  "
                case default; bt_str = "?? (other)  "
                end select
                write(*,"(i6,':',i6,'(',a2,',t=',a2,') - ',i6,'(',a2,',t=',a2,')   ',a12,f11.4)") &
                      k, b_i(k), ind2name(eleidx(b_i(k))), bcc_tname(bcc_tid(b_i(k))), &
                      b_j(k), ind2name(eleidx(b_j(k))), bcc_tname(bcc_tid(b_j(k))), bt_str, bcc_bval(k)
            end do
            if (ieqv == 1) then
                ng_max = maxval(equiv_grp)
                write(*,"(/,' Non-trivial topological equivalence groups (averaged):')")
                do g = 1, ng_max
                    nmem = count(equiv_grp == g)
                    if (nmem > 1) then
                        write(*,"(a,i4,a)", advance="no") "   Group ", g, ":"
                        do iatm = 1, ncenter
                            if (equiv_grp(iatm) == g) then
                                write(*,"(1x,i0,'(',a,')')", advance="no") iatm, trim(ind2name(eleidx(iatm)))
                            end if
                        end do
                        write(*,*)
                    end if
                end do
            end if
        end if

        write(*,*)
        if (ncenter > 1) then
            write(str_etot, "(f24.6)") e_tot
            if (scf_conv) then
                write(*,"(' AM1 SCF converged in ',i0,' cycles. Total AM1 energy = ',a,' eV')") niter_scf, trim(adjustl(str_etot))
            else
                write(*,"(' AM1 SCF stopped at ',i0,' cycles (unconverged). Total AM1 energy = ',a,' eV')") &
                      niter_scf, trim(adjustl(str_etot))
            end if
            write(*,*)
        end if
        if (ieqv == 1) then
            write(*,"(a,/)") " Note: Topological equivalence has been applied to the "//trim(mname)//" charges"
        end if
        write(*,"(a10,a10,a15,a13,a12)") "Atom", "BCC type", "AM1 Mulliken", "BCC shift", trim(mname)
        do iatm = 1, ncenter
            write(*,"(i6,'(',a2,')',a10,f15.6,f13.6,f13.6)") &
                  iatm, ind2name(eleidx(iatm)), bcc_tname(bcc_tid(iatm)), q_am1(iatm), q_bcc_shift(iatm), q_bcc(iatm)
        end do
        write(*,"(/,' Sum of atomic charges:',f14.8)") sum(q_bcc(:))
        if (chgnet_int == 0 .and. abs(sum(q_bcc(:))) < 1.0D-3) then
            dipvec(1) = sum(q_bcc(:) * xyz_bohr(1, :))
            dipvec(2) = sum(q_bcc(:) * xyz_bohr(2, :))
            dipvec(3) = sum(q_bcc(:) * xyz_bohr(3, :))
            dipnorm = sqrt(sum(dipvec(:)**2)) * au2debye
            write(*,"(' Dipole moment (X/Y/Z):',3f9.4,'  Total:',f8.4,' Debye')") &
                  dipvec(:) * au2debye, dipnorm
        end if
        if (allocated(frag1)) then
            write(*,"(' Fragment charge:',f14.8)") sum(q_bcc(frag1))
        end if
        call outatmchg(10, q_bcc(:))
        deallocate(b_i, b_j, bo_kek, bcc_btype, bcc_bval)
    end if
end do AM1BCCcyc
deallocate(eleidx, fchg_int, bcc_tid, equiv_grp, xyz_bohr, q_am1, q_bcc_shift, q_bcc_raw, q_bcc)
end subroutine


!!---- Compute parity-consistent default spin multiplicity (1 for even valence
!!     electron count, 2 for odd) from atomic numbers and integer net charge.
subroutine am1bcc_default_mult(natm, eleidx, chgnet_int, mult_def)
implicit none
integer,intent(in) :: natm, eleidx(natm), chgnet_int
integer,intent(out) :: mult_def
integer :: i, z, nval

nval = -chgnet_int
do i = 1, natm
    z = eleidx(i)
    if (z <= 2) then
        nval = nval + z
    else if (z <= 10) then
        nval = nval + (z - 2)
    else if (z <= 18) then
        nval = nval + (z - 10)
    else if (z <= 20) then
        nval = nval + (z - 18)
    else if (z >= 30 .and. z <= 36) then
        nval = nval + (z - 28)
    else if (z == 37 .or. z == 38) then
        nval = nval + (z - 36)
    else if (z >= 49 .and. z <= 54) then
        nval = nval + (z - 46)
    else if (z == 55 .or. z == 56) then
        nval = nval + (z - 54)
    else if (z >= 80 .and. z <= 83) then
        nval = nval + (z - 78)
    else
        nval = nval + z
    end if
end do
if (mod(abs(nval), 2) == 0) then
    mult_def = 1
else
    mult_def = 2
end if
end subroutine


!!---- Backward-compatible wrapper printing classic AM1-BCC warnings (used by outmol2).
subroutine am1bcc_print_warnings(natm, mult_int, chgnet_int, q_nat, warn_mask, scf_conv, n_missing_bcc)
implicit none
integer,intent(in) :: natm, mult_int, chgnet_int, q_nat, warn_mask, n_missing_bcc
logical,intent(in) :: scf_conv
call am1bcc_print_warnings_ver(1, natm, mult_int, chgnet_int, q_nat, warn_mask, scf_conv, n_missing_bcc)
end subroutine


!!---- Print human-readable AM1-BCC (ibcc_ver=1) or ABCG2 (ibcc_ver=2)
!!     perception, SCF, and parameter warnings.
subroutine am1bcc_print_warnings_ver(ibcc_ver, natm, mult_int, chgnet_int, q_nat, warn_mask, scf_conv, n_missing_bcc)
implicit none
integer,intent(in) :: ibcc_ver, natm, mult_int, chgnet_int, q_nat, warn_mask, n_missing_bcc
logical,intent(in) :: scf_conv
character(len=10) :: mname

if (scf_conv .and. mult_int == 1 .and. n_missing_bcc == 0 .and. warn_mask == 0) return
if (ibcc_ver == 2) then
    mname = "ABCG2"
else
    mname = "AM1-BCC"
end if

write(*,*)
if (.not. scf_conv) then
    write(*,"(a)") " WARNING: AM1 NDDO SCF did not reach full convergence; best-iteration density was used. &
    &Calculated "//trim(mname)//" charges may be inaccurate!"
end if
if (mult_int > 1) then
    write(*,"(a,i0,a)") " WARNING: Open-shell UHF calculation (multiplicity = ", mult_int, &
    "). Standard "//trim(mname)//" BCC parameters were parameterized for closed-shell molecules."
end if
if (n_missing_bcc > 0) then
    write(*,"(a,i0,a)") " WARNING: ", n_missing_bcc, " bond(s) lacked a published "//trim(mname)//" correction parameter &
    &(e.g., non-BCC element or unusual bond type); BCC=0.0 was applied to those bond(s)."
end if
if (btest(warn_mask, 0) .and. natm > 1) then
    write(*,"(a)") " WARNING: Non-organic or metal atom(s) detected. Standard "//trim(mname)//" parameters cover &
    &covalently bonded H, C, N, O, F, Si, P, S, Cl, Br, I."
end if
if (btest(warn_mask, 1)) then
    write(*,"(a)") " WARNING: Abnormal atomic coordination detected (possible missing hydrogens or distorted &
    &geometry). "//trim(mname)//" requires all hydrogens to be explicitly present."
end if
if (btest(warn_mask, 2)) then
    write(*,"(a,i0,a,i0,a)") " WARNING: Specified net charge (", chgnet_int, &
    ") differs from natural closed-shell valence (", q_nat, &
    "). Verify net charge and protonation state."
end if
if (btest(warn_mask, 3)) then
    write(*,"(a,i0,a)") " WARNING: Could not find an exact closed-shell Lewis assignment matching net charge (", &
    chgnet_int, "). Fallback bond orders were used for BCC typing."
end if
if (btest(warn_mask, 4)) then
    write(*,"(a)") " WARNING: Competing near-equivalent resonance/formal-charge assignments were detected."
end if
end subroutine


!!---- Pure external computational core for classic AM1-BCC atomic charges (0D).
!!     Backward-compatible entry point used by TRIPOS .mol2 export (outmol2);
!!     delegates to calcAM1BCC_engine(ibcc_ver=1) and maps dense type IDs to
!!     integer Jakalian (2002) BCC atom types (11..91, 0 for non-BCC elements).
subroutine calcAM1BCC_core(natm, eleidx, xyz_bohr, chgnet_int, mult_int, do_equiv, verbose, &
                           use_conn_in, conn_dim, conn_in, maxbond, &
                           nbond, b_i, b_j, bo_kek, fchg_int, bcc_atype, bcc_btype, bcc_bval, &
                           q_am1, q_bcc_shift, q_bcc_raw, q_bcc, equiv_grp, &
                           e_elec, e_core, e_tot, niter_scf, scf_conv, warn_mask, q_nat, n_missing_bcc, ierr)
implicit none
integer,intent(in) :: natm, eleidx(natm), chgnet_int, mult_int, conn_dim, maxbond
real*8,intent(in) :: xyz_bohr(3, natm)
logical,intent(in) :: do_equiv, verbose, use_conn_in
integer*2,intent(in) :: conn_in(conn_dim, conn_dim)
integer,intent(out) :: nbond, b_i(maxbond), b_j(maxbond), bo_kek(maxbond)
integer,intent(out) :: fchg_int(natm), bcc_atype(natm), bcc_btype(maxbond), equiv_grp(natm)
real*8,intent(out) :: bcc_bval(maxbond), q_am1(natm), q_bcc_shift(natm), q_bcc_raw(natm), q_bcc(natm)
real*8,intent(out) :: e_elec, e_core, e_tot
integer,intent(out) :: niter_scf, warn_mask, q_nat, n_missing_bcc, ierr
logical,intent(out) :: scf_conv

integer :: i, iost
integer,allocatable :: bcc_tid(:)
character(len=2) :: bcc_tname(0:62)

allocate(bcc_tid(natm))
call calcAM1BCC_engine(1, natm, eleidx, xyz_bohr, chgnet_int, mult_int, do_equiv, verbose, &
     use_conn_in, conn_dim, conn_in, maxbond, &
     nbond, b_i, b_j, bo_kek, fchg_int, bcc_tid, bcc_tname, bcc_btype, bcc_bval, &
     q_am1, q_bcc_shift, q_bcc_raw, q_bcc, equiv_grp, &
     e_elec, e_core, e_tot, niter_scf, scf_conv, warn_mask, q_nat, n_missing_bcc, ierr)

bcc_atype = 0
do i = 1, natm
    if (bcc_tid(i) >= 1 .and. bcc_tid(i) <= 26) then
        read(bcc_tname(bcc_tid(i)), *, iostat=iost) bcc_atype(i)
        if (iost /= 0) bcc_atype(i) = 0
    end if
end do
deallocate(bcc_tid)
end subroutine


!!---- Unified pure external computational core for classic AM1-BCC (ibcc_ver=1)
!!     and AmberTools 26 ABCG2 (ibcc_ver=2) atomic charges on 0D systems.
!!     Outputs dense atom type IDs bcc_tid(natm) in 0..62 and 2-character labels
!!     bcc_tname(0:62) ('--' for non-BCC, '11'..'91', '1A', '2X', '3X', '7X', etc.).
!!     Error codes (ierr):
!!       0 = Success (SCF ran; check scf_conv for tight convergence status)
!!       1 = Unsupported element (missing AM1 parameters in semiempirical.f90)
!!       2 = Invalid total electron count or spin multiplicity
!!       3 = Overlapping atoms (< 0.25 Angstrom)
!!       4 = Perceived number of bonds exceeded maxbond buffer
!!       5 = Fock matrix diagonalization error during AM1 SCF
!!       6 = Insufficient memory to allocate AM1 SCF matrices
subroutine calcAM1BCC_engine(ibcc_ver, natm, eleidx, xyz_bohr, chgnet_int, mult_int, do_equiv, verbose, &
                             use_conn_in, conn_dim, conn_in, maxbond, &
                             nbond, b_i, b_j, bo_kek, fchg_int, bcc_tid, bcc_tname, bcc_btype, bcc_bval, &
                             q_am1, q_bcc_shift, q_bcc_raw, q_bcc, equiv_grp, &
                             e_elec, e_core, e_tot, niter_scf, scf_conv, warn_mask, q_nat, n_missing_bcc, ierr)
implicit none
integer,intent(in) :: ibcc_ver, natm, eleidx(natm), chgnet_int, mult_int, conn_dim, maxbond
real*8,intent(in) :: xyz_bohr(3, natm)
logical,intent(in) :: do_equiv, verbose, use_conn_in
integer*2,intent(in) :: conn_in(conn_dim, conn_dim)
integer,intent(out) :: nbond, b_i(maxbond), b_j(maxbond), bo_kek(maxbond)
integer,intent(out) :: fchg_int(natm), bcc_tid(natm), bcc_btype(maxbond), equiv_grp(natm)
character(len=2),intent(out) :: bcc_tname(0:62)
real*8,intent(out) :: bcc_bval(maxbond), q_am1(natm), q_bcc_shift(natm), q_bcc_raw(natm), q_bcc(natm)
real*8,intent(out) :: e_elec, e_core, e_tot
integer,intent(out) :: niter_scf, warn_mask, q_nat, n_missing_bcc, ierr
logical,intent(out) :: scf_conv

real*8,parameter :: b2a_loc = 0.529177210903D0
integer,parameter :: maxnb = 12, maxrlen = 32, ntype_max = 62
integer :: i, k, u, v, ti, tj, pi, pj, bt, ierr_scf, ierr_conn, n_xcell_conn, maxring, nring
integer :: ng_max, g
integer :: bcc_parent(0:ntype_max), bcc_tint(0:ntype_max)
integer,allocatable :: base_tint(:), cnt_grp(:)
real*8 :: cellv_dummy(3, 3), ginv_dummy(3, 3), cell_h_dummy(3), bval
real*8,allocatable :: bcc_tab(:,:,:), qsum_grp(:)
logical,allocatable :: bcc_has(:,:,:)
integer,allocatable :: b_shift(:,:), nnb(:), nb_atm(:,:), nb_bnd(:,:)
integer,allocatable :: ring_len(:), ring_atms(:,:)
real*8,allocatable :: xyz_ang(:,:), b_len(:)
logical,allocatable :: b_long(:), atm_ar1(:), atm_ar2(:), atm_ar3(:), ring_ar1(:), ring_ar2(:), bnd_ar12(:)

nbond = 0; b_i = 0; b_j = 0; bo_kek = 1
fchg_int = 0; bcc_tid = 0; bcc_btype = 1; bcc_bval = 0.0D0
bcc_tname = "--"
q_am1 = 0.0D0; q_bcc_shift = 0.0D0; q_bcc_raw = 0.0D0; q_bcc = 0.0D0
do i = 1, natm
    equiv_grp(i) = i
end do
e_elec = 0.0D0; e_core = 0.0D0; e_tot = 0.0D0
niter_scf = 0; scf_conv = .false.; warn_mask = 0; q_nat = chgnet_int; n_missing_bcc = 0; ierr = 0

if (natm <= 0) then
    ierr = 2
    return
end if

! Load BCC/ABCG2 parameter table and type labels early so bcc_tname is always initialized
allocate(bcc_tab(ntype_max, ntype_max, 11), bcc_has(ntype_max, ntype_max, 11))
call am1bcc_load_params_ver(ibcc_ver, bcc_tab, bcc_has, bcc_parent, bcc_tint, bcc_tname)

! Step 1: Run native AM1 NDDO SCF (semiempirical.f90) to get baseline AM1 Mulliken/Coulson charges
call am1_scf_core(natm, eleidx, xyz_bohr, chgnet_int, mult_int, verbose, &
                  q_am1, e_elec, e_core, e_tot, niter_scf, scf_conv, ierr_scf)
if (ierr_scf == 1 .or. ierr_scf == 2 .or. ierr_scf == 3 .or. ierr_scf == 5 .or. ierr_scf == 6) then
    ierr = ierr_scf
    deallocate(bcc_tab, bcc_has)
    return
end if
! Note: ierr_scf == 4 means SCF reached max_iter (scf_conv = .false.); continue with best density + warning

! Single-atom / isolated monoatomic ion fast path
if (natm == 1) then
    q_bcc_raw(1) = q_am1(1)
    q_bcc(1) = q_am1(1)
    deallocate(bcc_tab, bcc_has)
    return
end if

! Step 2: Perceive 0D molecular connectivity, Kekule bond orders, formal charges, and SSSR rings
allocate(xyz_ang(3, natm), b_len(maxbond), b_shift(3, maxbond), b_long(maxbond))
xyz_ang = xyz_bohr * b2a_loc
b_len = 0.0D0; b_shift = 0; b_long = .false.
cellv_dummy = 0.0D0; ginv_dummy = 0.0D0; cell_h_dummy = 1.0D30

call mmff94_perceive_conn_pbc(natm, eleidx, xyz_ang, .true., &
     0, cellv_dummy, ginv_dummy, cell_h_dummy, use_conn_in, conn_dim, conn_in, maxbond, &
     nbond, b_i, b_j, b_shift, b_len, b_long, n_xcell_conn, ierr_conn)
if (ierr_conn == 2) then
    ierr = 3
    deallocate(xyz_ang, b_len, b_shift, b_long, bcc_tab, bcc_has)
    return
else if (ierr_conn == 3) then
    ierr = 4
    deallocate(xyz_ang, b_len, b_shift, b_long, bcc_tab, bcc_has)
    return
end if

if (nbond > 0) then
    call mmff94_perceive_3d(natm, eleidx, xyz_ang, chgnet_int, 0, cellv_dummy, &
         nbond, b_i(1:nbond), b_j(1:nbond), b_shift(:, 1:nbond), b_len(1:nbond), b_long(1:nbond), &
         bo_kek(1:nbond), fchg_int, warn_mask, q_nat)
    call mmff94_cleanup_hypervalent(natm, eleidx, nbond, b_i(1:nbond), b_j(1:nbond), &
         bo_kek(1:nbond), fchg_int)
end if

allocate(nnb(natm), nb_atm(maxnb, natm), nb_bnd(maxnb, natm))
call mmff94_build_adj(natm, nbond, b_i(1:max(1, nbond)), b_j(1:max(1, nbond)), maxnb, nnb, nb_atm, nb_bnd)

maxring = max(512, 8 * natm)
allocate(ring_len(maxring), ring_atms(maxrlen, maxring))
nring = 0
if (nbond > 0) then
    call mmff94_find_rings(natm, nbond, b_i(1:nbond), b_j(1:nbond), b_shift(:, 1:nbond), b_long(1:nbond), &
         maxnb, nnb, nb_atm, nb_bnd, maxring, maxrlen, nring, ring_len, ring_atms)
end if

! Step 3: Classify AM1-BCC / ABCG2 ring aromaticity (AR1/AR2/AR3 + Note 6 for 5-rings fused to AR1 6-rings)
allocate(atm_ar1(natm), atm_ar2(natm), atm_ar3(natm))
allocate(ring_ar1(max(1, nring)), ring_ar2(max(1, nring)), bnd_ar12(max(1, nbond)))
call am1bcc_set_aromaticity(natm, eleidx, nbond, b_i(1:max(1, nbond)), b_j(1:max(1, nbond)), &
     bo_kek(1:max(1, nbond)), fchg_int, maxnb, nnb, nb_atm, nb_bnd, &
     nring, ring_len(1:max(1, nring)), ring_atms(:, 1:max(1, nring)), maxrlen, &
     atm_ar1, atm_ar2, atm_ar3, ring_ar1, ring_ar2, bnd_ar12)

! Step 4: Assign AM1-BCC / ABCG2 bond types (1, 2, 3, 6, 7, 8, 9)
if (nbond > 0) then
    call am1bcc_assign_bond_types(natm, eleidx, nbond, b_i(1:nbond), b_j(1:nbond), &
         bo_kek(1:nbond), fchg_int, maxnb, nnb, nb_atm, nb_bnd, bnd_ar12(1:nbond), bcc_btype(1:nbond))
end if

! Step 5: Assign atom type IDs (1..26 for classic AM1-BCC, 1..62 for AmberTools 26 ABCG2)
call am1bcc_assign_atom_types_ver(ibcc_ver, natm, eleidx, nbond, bcc_btype(1:max(1, nbond)), &
     maxnb, nnb, nb_atm, nb_bnd, &
     nring, ring_len(1:max(1, nring)), ring_atms(:, 1:max(1, nring)), maxrlen, &
     atm_ar1, atm_ar2, atm_ar3, bcc_tid)

! Step 6: Apply antisymmetric BCC / ABCG2 bond charge corrections with CORR parent fallback
q_bcc_shift = 0.0D0
bcc_bval = 0.0D0
n_missing_bcc = 0
do k = 1, nbond
    u = b_i(k)
    v = b_j(k)
    ti = bcc_tid(u)
    tj = bcc_tid(v)
    bt = bcc_btype(k)
    if (ti >= 1 .and. ti <= ntype_max .and. tj >= 1 .and. tj <= ntype_max .and. bt >= 1 .and. bt <= 11) then
        if (ti == tj) then
            bval = 0.0D0
        else if (bcc_has(ti, tj, bt)) then
            bval = bcc_tab(ti, tj, bt)
        else
            pi = bcc_parent(ti)
            if (pi == 0) pi = ti
            pj = bcc_parent(tj)
            if (pj == 0) pj = tj
            if (pj /= tj .and. bcc_has(ti, pj, bt)) then
                bval = bcc_tab(ti, pj, bt)
            else if (pi /= ti .and. bcc_has(pi, tj, bt)) then
                bval = bcc_tab(pi, tj, bt)
            else if ((pi /= ti .or. pj /= tj) .and. bcc_has(pi, pj, bt)) then
                bval = bcc_tab(pi, pj, bt)
            else
                bval = 0.0D0
                n_missing_bcc = n_missing_bcc + 1
            end if
        end if
    else
        bval = 0.0D0
        if (ti /= tj .or. ti == 0) n_missing_bcc = n_missing_bcc + 1
    end if
    bcc_bval(k) = bval
    q_bcc_shift(u) = q_bcc_shift(u) + bval
    q_bcc_shift(v) = q_bcc_shift(v) - bval
end do

q_bcc_raw(:) = q_am1(:) + q_bcc_shift(:)

! Step 7: Topological equivalence partitioning (using CORR-resolved base types so
! resonance-broken subtypes such as guanidinium 2Y/23 preserve full symmetry)
allocate(base_tint(natm))
do i = 1, natm
    base_tint(i) = bcc_tint(bcc_tid(i))
end do
call am1bcc_find_equiv_groups(natm, eleidx, nbond, base_tint, bcc_btype(1:max(1, nbond)), &
     maxnb, nnb, nb_atm, nb_bnd, equiv_grp)
deallocate(base_tint)

if (do_equiv) then
    ng_max = maxval(equiv_grp)
    allocate(qsum_grp(max(1, ng_max)), cnt_grp(max(1, ng_max)))
    qsum_grp = 0.0D0
    cnt_grp = 0
    do i = 1, natm
        g = equiv_grp(i)
        qsum_grp(g) = qsum_grp(g) + q_bcc_raw(i)
        cnt_grp(g) = cnt_grp(g) + 1
    end do
    do g = 1, ng_max
        if (cnt_grp(g) > 0) qsum_grp(g) = qsum_grp(g) / dble(cnt_grp(g))
    end do
    do i = 1, natm
        q_bcc(i) = qsum_grp(equiv_grp(i))
    end do
    deallocate(qsum_grp, cnt_grp)
else
    q_bcc(:) = q_bcc_raw(:)
end if

deallocate(xyz_ang, b_len, b_shift, b_long, nnb, nb_atm, nb_bnd, ring_len, ring_atms)
deallocate(atm_ar1, atm_ar2, atm_ar3, ring_ar1, ring_ar2, bnd_ar12, bcc_tab, bcc_has)
end subroutine


!!---- Load the complete published Jakalian et al. (2002) AM1-BCC table
!!     (ibcc_ver=1: 405 entries from BCCPARM.DAT) or the full AmberTools 26
!!     ABCG2 table (ibcc_ver=2: 439 entries + 36 CORR parent mappings from
!!     BCCPARM_ABCG2.DAT; He et al., J. Chem. Phys., 153, 114502, 2020) into
!!     antisymmetric dense lookup arrays bcc_tab(ti,tj,bt) = -bcc_tab(tj,ti,bt).
subroutine am1bcc_load_params_ver(ibcc_ver, bcc_tab, bcc_has, bcc_parent, bcc_tint, bcc_tname)
implicit none
integer,intent(in) :: ibcc_ver
real*8,intent(out) :: bcc_tab(62, 62, 11)
logical,intent(out) :: bcc_has(62, 62, 11)
integer,intent(out) :: bcc_parent(0:62), bcc_tint(0:62)
character(len=2),intent(out) :: bcc_tname(0:62)

integer :: k, t1, t2, bt
character(len=2),parameter :: tname_all(62) = [ &
  '11', '12', '13', '14', '15', '16', '17', '21', '22', '23', '24', '25', &
  '31', '32', '33', '41', '42', '51', '52', '53', '61', '71', '72', '73', &
  '74', '91', '2X', '2F', '2Y', '20', '2W', '2V', '2U', '2T', '2A', '2B', &
  '2C', '2D', '2E', '29', '28', '27', '26', '3X', '3Y', '30', '34', '3F', &
  '3P', '3Q', '3S', '18', '19', '1A', '43', '44', '50', '54', '7X', '7Y', &
  '7Z', '7W' ]
integer,parameter :: tint_all(62) = [ &
  11,12,13,14,15,16,17,21,22,23,24,25,31,32,33,41, &
  42,51,52,53,61,71,72,73,74,91,21,21,23,20,22,22, &
  22,22,24,24,24,24,24,29,28,27,26,31,31,30,34,31, &
  31,31,31,18,19,14,43,44,50,54,71,72,73,74 ]
integer,parameter :: par_abcg2(62) = [ &
   0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, &
   0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 8, 8,10,10, 9, 9, &
   9, 9,11,11,11,11,11,11,11,11,11,13,13,13,13,13, &
  13,13,13, 1, 1, 4,17,17,18,18,22,23,24,25 ]
integer,parameter :: nbcc1 = 405
integer,parameter :: bcc1_key(3, nbcc1) = reshape([ &
   1, 1, 1,  1, 2, 1,  1, 3, 1,  1, 4, 1,  1, 5, 1,  1, 6, 1, &
   1, 7, 1,  1, 8, 1,  1, 9, 1,  1,10, 1,  1,11, 1,  1,12, 1, &
   1,13, 1,  1,16, 1,  1,17, 1,  1,18, 1,  1,19, 1,  1,20, 1, &
   1,21, 1,  1,22, 1,  1,23, 1,  1,24, 1,  1,25, 1,  1,26, 1, &
   2, 2, 1,  2, 3, 1,  2, 4, 1,  2, 5, 1,  2, 6, 1,  2, 7, 1, &
   2, 8, 1,  2, 9, 1,  2,10, 1,  2,11, 1,  2,12, 1,  2,13, 1, &
   2,16, 1,  2,17, 1,  2,18, 1,  2,19, 1,  2,20, 1,  2,21, 1, &
   2,22, 1,  2,23, 1,  2,24, 1,  2,25, 1,  2,26, 1,  3, 3, 1, &
   3, 4, 1,  3, 5, 1,  3, 6, 1,  3, 7, 1,  3, 8, 1,  3, 9, 1, &
   3,10, 1,  3,11, 1,  3,12, 1,  3,13, 1,  3,16, 1,  3,17, 1, &
   3,18, 1,  3,19, 1,  3,20, 1,  3,22, 1,  3,23, 1,  3,24, 1, &
   3,25, 1,  3,26, 1,  4, 4, 1,  4, 5, 1,  4, 6, 1,  4, 7, 1, &
   4, 9, 1,  4,10, 1,  4,11, 1,  4,12, 1,  4,13, 1,  4,16, 1, &
   4,17, 1,  4,18, 1,  4,19, 1,  4,20, 1,  4,22, 1,  4,23, 1, &
   4,24, 1,  4,25, 1,  4,26, 1,  5, 5, 1,  5, 6, 1,  5, 7, 1, &
   5, 8, 1,  5, 9, 1,  5,10, 1,  5,11, 1,  5,12, 1,  5,13, 1, &
   5,16, 1,  5,17, 1,  5,18, 1,  5,19, 1,  5,20, 1,  5,21, 1, &
   5,22, 1,  5,23, 1,  5,24, 1,  5,25, 1,  5,26, 1,  6, 6, 1, &
   6, 7, 1,  6, 8, 1,  6, 9, 1,  6,10, 1,  6,11, 1,  6,12, 1, &
   6,13, 1,  6,16, 1,  6,17, 1,  6,18, 1,  6,19, 1,  6,20, 1, &
   6,21, 1,  6,22, 1,  6,23, 1,  6,24, 1,  6,25, 1,  6,26, 1, &
   7, 7, 1,  7, 8, 1,  7, 9, 1,  7,10, 1,  7,11, 1,  7,12, 1, &
   7,13, 1,  7,16, 1,  7,17, 1,  7,18, 1,  7,19, 1,  7,20, 1, &
   7,22, 1,  7,23, 1,  7,24, 1,  7,25, 1,  7,26, 1,  8, 8, 1, &
   8, 9, 1,  8,10, 1,  8,11, 1,  8,13, 1,  8,16, 1,  8,17, 1, &
   8,18, 1,  8,19, 1,  8,20, 1,  8,21, 1,  8,22, 1,  8,23, 1, &
   8,24, 1,  8,25, 1,  8,26, 1,  9, 9, 1,  9,10, 1,  9,11, 1, &
   9,12, 1,  9,13, 1,  9,16, 1,  9,17, 1,  9,18, 1,  9,19, 1, &
   9,20, 1,  9,22, 1,  9,23, 1,  9,24, 1,  9,25, 1,  9,26, 1, &
  10,10, 1, 10,11, 1, 10,13, 1, 10,16, 1, 10,17, 1, 10,18, 1, &
  10,20, 1, 10,21, 1, 10,22, 1, 10,23, 1, 10,24, 1, 10,26, 1, &
  11,11, 1, 11,12, 1, 11,13, 1, 11,16, 1, 11,17, 1, 11,18, 1, &
  11,19, 1, 11,20, 1, 11,21, 1, 11,22, 1, 11,23, 1, 11,24, 1, &
  11,25, 1, 11,26, 1, 12,26, 1, 13,13, 1, 13,16, 1, 13,17, 1, &
  13,18, 1, 13,19, 1, 13,20, 1, 13,21, 1, 13,22, 1, 13,23, 1, &
  13,24, 1, 13,25, 1, 13,26, 1, 16,16, 1, 16,17, 1, 16,18, 1, &
  16,21, 1, 16,22, 1, 16,23, 1, 16,24, 1, 16,25, 1, 16,26, 1, &
  17,17, 1, 17,18, 1, 17,19, 1, 17,22, 1, 17,23, 1, 17,24, 1, &
  17,26, 1, 18,18, 1, 18,19, 1, 18,20, 1, 18,21, 1, 18,22, 1, &
  18,23, 1, 18,24, 1, 18,26, 1, 19,19, 1, 19,23, 1, 19,26, 1, &
  20,22, 1, 20,23, 1, 20,24, 1, 20,25, 1, 20,26, 1, 21,23, 1, &
  21,26, 1,  2, 2, 2,  2, 5, 2,  3,10, 2,  3,11, 2,  3,12, 2, &
   3,16, 2,  3,17, 2,  4,13, 2,  4,14, 2,  4,15, 2,  4,18, 2, &
   4,19, 2,  4,20, 2,  5, 5, 2,  5,11, 2,  5,13, 2,  5,17, 2, &
   5,18, 2,  5,19, 2, 10,11, 2, 11,11, 2, 11,12, 2, 11,13, 2, &
  11,16, 2, 11,17, 2, 11,18, 2, 11,19, 2, 11,20, 2, 12,12, 2, &
  13,16, 2, 13,17, 2, 13,18, 2, 13,19, 2, 13,20, 2, 16,16, 2, &
  17,18, 2, 18,19, 2,  5, 5, 3,  5,12, 3, 12,12, 3,  8,13, 6, &
   9,13, 6, 10,13, 6, 11,13, 6, 12,13, 6, 12,18, 6,  6, 6, 7, &
   6, 7, 7,  6,10, 7,  6,13, 7,  6,16, 7,  6,18, 7,  7, 7, 7, &
   7,10, 7,  7,11, 7,  7,13, 7,  7,16, 7,  7,18, 7, 10,10, 7, &
  10,11, 7, 10,13, 7, 10,16, 7, 10,18, 7, 11,11, 7, 11,13, 7, &
  11,16, 7, 11,18, 7, 13,16, 7, 13,18, 7, 16,18, 7, 18,18, 7, &
   6, 6, 8,  6, 7, 8,  6,10, 8,  6,13, 8,  6,16, 8,  6,18, 8, &
   7, 7, 8,  7,10, 8,  7,11, 8,  7,13, 8,  7,16, 8,  7,18, 8, &
  10,11, 8, 11,11, 8, 11,16, 8,  1,13, 9,  1,18, 9,  2,13, 9, &
   2,18, 9,  3,13, 9,  3,18, 9,  4,13, 9,  4,18, 9,  5,13, 9, &
   5,18, 9,  6,13, 9,  6,18, 9,  7,13, 9,  7,18, 9, 10,13, 9, &
  13,16, 9, 13,17, 9, 13,18, 9, 13,19, 9, 13,20, 9, 18,20, 9, &
   6, 6,10,  6, 7,10,  6,10,10,  6,13,10,  6,16,10,  6,18,10, &
   7, 7,10,  7,10,10,  7,11,10,  7,13,10,  7,16,10,  7,18,10, &
  10,10,10, 10,11,10, 10,13,10, 10,16,10, 10,18,10, 11,11,10, &
  11,13,10, 11,16,10, 11,18,10, 13,16,10, 13,18,10, 16,18,10, &
  18,18,10,  1, 1,11,  2, 2,11,  3, 3,11,  4, 4,11,  5, 5,11, &
   6, 6,11,  7, 7,11,  8, 8,11,  9, 9,11, 10,10,11, 11,11,11, &
  12,12,11, 13,13,11, 14,14,11, 15,15,11, 16,16,11, 17,17,11, &
  18,18,11, 19,19,11, 20,20,11, 21,21,11, 22,22,11, 23,23,11, &
  24,24,11, 25,25,11, 26,26,11 ], [3, nbcc1])
real*8,parameter :: bcc1_val(nbcc1) = [ &
    0.0000D0,   0.0042D0,  -0.0753D0,  -0.0500D0,  -0.0269D0,   0.0073D0,  -0.0943D0,   0.1582D0, &
    0.0374D0,  -0.0193D0,   0.1252D0,   0.1825D0,   0.0718D0,   0.2579D0,   0.4078D0,   0.1821D0, &
    0.4263D0,   0.4608D0,   0.1540D0,   0.0713D0,   0.0734D0,   0.1274D0,   0.3009D0,   0.0393D0, &
    0.0000D0,  -0.0866D0,  -0.0192D0,   0.0333D0,   0.0118D0,  -0.1098D0,   0.0820D0,   0.0026D0, &
   -0.0271D0,   0.1406D0,   0.4897D0,   0.0441D0,   0.2986D0,   0.4154D0,   0.2406D0,   0.4307D0, &
    0.4509D0,   0.2128D0,   0.0625D0,   0.0844D0,   0.1257D0,   0.2728D0,   0.0000D0,   0.0000D0, &
    0.0693D0,   0.0302D0,   0.0839D0,  -0.0297D0,   0.1522D0,   0.0069D0,   0.0388D0,   0.2193D0, &
    0.2406D0,   0.1336D0,   0.3529D0,   0.5230D0,   0.2242D0,   0.4296D0,   0.5077D0,   0.1055D0, &
    0.1123D0,   0.1253D0,   0.2752D0,   0.1292D0,   0.0000D0,  -0.0308D0,   0.0206D0,  -0.0895D0, &
    0.0670D0,  -0.0432D0,   0.1394D0,   0.0070D0,   0.0901D0,   0.2828D0,   0.4820D0,   0.1826D0, &
    0.4319D0,   0.4840D0,   0.1115D0,   0.0486D0,   0.1106D0,   0.2601D0,   0.0928D0,   0.0000D0, &
    0.0040D0,  -0.1070D0,   0.0558D0,   0.0062D0,  -0.0543D0,   0.0520D0,   0.0798D0,   0.0286D0, &
    0.3987D0,   0.3545D0,   0.2251D0,   0.4586D0,   0.4018D0,   0.2343D0,   0.0021D0,   0.0899D0, &
    0.2338D0,   0.2886D0,   0.0575D0,   0.0000D0,  -0.1075D0,   0.0816D0,  -0.0074D0,  -0.0452D0, &
    0.1394D0,   0.1877D0,   0.0451D0,   0.3270D0,   0.3895D0,   0.2269D0,   0.4285D0,   0.4445D0, &
    0.1938D0,   0.0349D0,   0.0784D0,   0.1401D0,   0.2859D0,   0.0000D0,   0.0000D0,   0.1929D0, &
    0.0799D0,   0.0635D0,   0.2190D0,   0.2100D0,   0.1703D0,   0.4597D0,   0.4543D0,   0.3273D0, &
    0.5416D0,   0.5169D0,   0.1402D0,   0.1660D0,   0.2312D0,   0.3528D0,   0.1369D0,   0.0000D0, &
   -0.0302D0,  -0.1185D0,   0.0867D0,  -0.0517D0,   0.2527D0,   0.2947D0,   0.0757D0,   0.3531D0, &
    0.3359D0,   0.1037D0,  -0.0204D0,  -0.0369D0,   0.0876D0,   0.1898D0,  -0.2048D0,   0.0000D0, &
   -0.0327D0,   0.1326D0,   0.0235D0,  -0.0059D0,   0.1682D0,   0.3046D0,   0.1593D0,   0.3657D0, &
    0.3322D0,  -0.0155D0,  -0.0015D0,   0.0838D0,   0.2067D0,  -0.0865D0,   0.0000D0,   0.1794D0, &
    0.0202D0,   0.2538D0,   0.4175D0,   0.2024D0,   0.3418D0,   0.1766D0,   0.0561D0,   0.0642D0, &
    0.1802D0,  -0.0497D0,   0.0000D0,   0.1043D0,  -0.0985D0,   0.1287D0,   0.1498D0,   0.0315D0, &
    0.1731D0,   0.2714D0,   0.1150D0,  -0.0554D0,  -0.0603D0,   0.0192D0,   0.1171D0,  -0.2444D0, &
   -0.1634D0,   0.0000D0,   0.2229D0,   0.2336D0,   0.0442D0,   0.2152D0,   0.2093D0,   0.0083D0, &
    0.0375D0,   0.0014D0,   0.0699D0,   0.1712D0,  -0.2010D0,   0.0000D0,   0.2762D0,  -0.1072D0, &
    0.0592D0,  -0.2769D0,  -0.2065D0,  -0.1309D0,   0.0181D0,  -0.1593D0,   0.0000D0,  -0.3626D0, &
    0.0675D0,  -0.1976D0,  -0.3077D0,  -0.2425D0,  -0.3756D0,   0.0000D0,   0.2576D0,   0.2971D0, &
   -0.0936D0,  -0.0547D0,  -0.0260D0,   0.1105D0,  -0.1718D0,   0.0000D0,  -0.2350D0,  -0.4040D0, &
   -0.2041D0,  -0.2761D0,  -0.1970D0,  -0.1490D0,  -0.4588D0,  -0.0555D0,  -0.0258D0,   0.0000D0, &
   -0.0631D0,   0.0547D0,   0.2877D0,   0.1624D0,   0.2496D0,   0.6836D0,   0.2391D0,   0.1890D0, &
    0.2755D0,   0.2834D0,   0.4447D0,   0.5617D0,   0.0000D0,   0.2204D0,   0.2335D0,   0.7150D0, &
    0.3429D0,   0.3052D0,   0.1731D0,   0.0000D0,   0.0040D0,  -0.0467D0,   0.0535D0,   0.4287D0, &
    0.1684D0,   0.3764D0,   0.4265D0,   0.0000D0,   0.1315D0,   0.2707D0,   0.1583D0,   0.2718D0, &
    0.2792D0,   0.0000D0,  -0.5630D0,   0.3295D0,   0.0000D0,   0.3258D0,   0.0000D0,  -0.1168D0, &
    0.0465D0,   0.1317D0,  -0.0817D0,  -0.0543D0,   0.1473D0,   0.0000D0,  -0.0653D0,  -0.0243D0, &
   -0.1518D0,   0.2240D0,   0.2699D0,   0.0000D0,   0.0885D0,   0.2630D0,   0.1294D0,   0.2464D0, &
    0.3144D0,   0.0000D0,   0.1698D0,   0.0677D0,   0.1806D0,   0.1565D0,   0.0000D0,  -0.0723D0, &
    0.0456D0,   0.0419D0,   0.0710D0,   0.0983D0,   0.0587D0,   0.0000D0,   0.0000D0,  -0.0653D0, &
   -0.0243D0,  -0.1518D0,   0.2240D0,   0.2699D0,   0.0000D0,   0.0885D0,   0.2630D0,   0.1294D0, &
    0.2464D0,   0.3144D0,   0.1698D0,   0.0000D0,   0.0456D0,   0.1615D0,   0.0833D0,   0.1844D0, &
    0.1879D0,   0.3046D0,   0.1969D0,   0.2653D0,   0.1713D0,   0.2549D0,   0.3281D0,   0.2797D0, &
    0.2541D0,   0.3370D0,   0.3476D0,  -0.1500D0,   0.2354D0,   0.3195D0,   0.1530D0,   0.3916D0, &
    0.3228D0,   0.5218D0,   0.0000D0,  -0.0653D0,  -0.0243D0,  -0.1518D0,   0.2240D0,   0.2699D0, &
    0.0000D0,   0.0885D0,   0.2630D0,   0.1294D0,   0.2464D0,   0.3144D0,   0.0000D0,   0.1698D0, &
    0.0677D0,   0.1806D0,   0.1565D0,   0.0000D0,  -0.0723D0,   0.0456D0,   0.0419D0,   0.0710D0, &
    0.0983D0,   0.0587D0,   0.0000D0,   0.0000D0,   0.0000D0,   0.0000D0,   0.0000D0,   0.0000D0, &
    0.0000D0,   0.0000D0,   0.0000D0,   0.0000D0,   0.0000D0,   0.0000D0,   0.0000D0,   0.0000D0, &
    0.0000D0,   0.0000D0,   0.0000D0,   0.0000D0,   0.0000D0,   0.0000D0,   0.0000D0,   0.0000D0, &
    0.0000D0,   0.0000D0,   0.0000D0,   0.0000D0,   0.0000D0 ]
integer,parameter :: nbcc2 = 439
integer,parameter :: bcc2_key(3, nbcc2) = reshape([ &
   1, 1, 1,  1, 2, 1,  1, 3, 1,  1, 4, 1,  1, 5, 1,  1, 6, 1, &
   1, 7, 1,  1, 8, 1,  1, 9, 1,  1,10, 1,  1,11, 1,  1,12, 1, &
   1,47, 1,  1,13, 1,  1,49, 1,  1,50, 1,  1,16, 1,  1,17, 1, &
   1,57, 1,  1,18, 1,  1,58, 1,  1,19, 1,  1,20, 1,  1,21, 1, &
   1,59, 1,  1,22, 1,  1,60, 1,  1,23, 1,  1,61, 1,  1,24, 1, &
   1,62, 1,  1,25, 1,  1,26, 1,  2, 2, 1,  2, 3, 1,  2, 4, 1, &
   2, 5, 1,  2, 6, 1,  2, 7, 1,  2, 8, 1,  2, 9, 1,  2,10, 1, &
   2,11, 1,  2,12, 1,  2,13, 1,  2,16, 1,  2,17, 1,  2,18, 1, &
   2,19, 1,  2,20, 1,  2,21, 1,  2,22, 1,  2,23, 1,  2,24, 1, &
   2,25, 1,  2,26, 1,  3, 3, 1,  3, 4, 1,  3, 5, 1,  3, 6, 1, &
   3, 7, 1,  3, 8, 1,  3, 9, 1,  3,10, 1,  3,11, 1,  3,12, 1, &
   3,13, 1,  3,16, 1,  3,17, 1,  3,18, 1,  3,19, 1,  3,20, 1, &
   3,22, 1,  3,23, 1,  3,24, 1,  3,25, 1,  3,26, 1,  4, 4, 1, &
   4, 5, 1,  4, 6, 1,  4, 7, 1,  4, 9, 1,  4,10, 1,  4,11, 1, &
   4,12, 1,  4,13, 1,  4,16, 1,  4,17, 1,  4,18, 1,  4,19, 1, &
   4,20, 1,  4,22, 1,  4,23, 1,  4,24, 1,  4,25, 1,  4,26, 1, &
   5, 5, 1,  5, 6, 1,  5, 7, 1,  5, 8, 1,  5, 9, 1,  5,10, 1, &
   5,11, 1,  5,12, 1,  5,13, 1,  5,16, 1,  5,17, 1,  5,18, 1, &
   5,19, 1,  5,20, 1,  5,21, 1,  5,22, 1,  5,23, 1,  5,24, 1, &
   5,25, 1,  5,26, 1,  6, 6, 1,  6, 7, 1,  6, 8, 1,  6,34, 1, &
   6, 9, 1,  6,10, 1,  6,11, 1,  6,12, 1,  6,13, 1,  6,49, 1, &
   6,50, 1,  6,16, 1,  6,17, 1,  6,18, 1,  6,19, 1,  6,20, 1, &
   6,21, 1,  6,22, 1,  6,23, 1,  6,24, 1,  6,25, 1,  6,26, 1, &
   7, 7, 1,  7, 8, 1,  7, 9, 1,  7,10, 1,  7,11, 1,  7,12, 1, &
   7,13, 1,  7,16, 1,  7,17, 1,  7,18, 1,  7,19, 1,  7,20, 1, &
   7,22, 1,  7,23, 1,  7,24, 1,  7,25, 1,  7,26, 1,  8, 8, 1, &
   8, 9, 1,  8,10, 1,  8,11, 1,  8,13, 1,  8,16, 1,  8,17, 1, &
   8,18, 1,  8,19, 1,  8,20, 1,  8,21, 1,  8,22, 1,  8,23, 1, &
   8,24, 1,  8,25, 1, 28,26, 1,  8,26, 1,  9, 9, 1,  9,10, 1, &
   9,11, 1,  9,12, 1,  9,13, 1,  9,16, 1,  9,17, 1,  9,18, 1, &
   9,19, 1,  9,20, 1,  9,22, 1,  9,23, 1,  9,24, 1,  9,25, 1, &
  33,26, 1, 34,26, 1,  9,26, 1, 10,10, 1, 10,11, 1, 10,13, 1, &
  10,16, 1, 10,17, 1, 10,18, 1, 10,20, 1, 10,21, 1, 10,22, 1, &
  10,23, 1, 10,24, 1, 10,26, 1, 11,11, 1, 11,12, 1, 39,13, 1, &
  11,13, 1, 11,16, 1, 11,17, 1, 11,18, 1, 11,19, 1, 11,20, 1, &
  11,21, 1, 11,22, 1, 11,23, 1, 11,24, 1, 11,25, 1, 11,26, 1, &
  12,26, 1, 13,13, 1, 13,16, 1, 13,17, 1, 13,18, 1, 13,19, 1, &
  13,20, 1, 13,21, 1, 13,22, 1, 13,23, 1, 13,24, 1, 13,25, 1, &
  46,26, 1, 13,26, 1, 49,26, 1, 50,26, 1, 51,26, 1, 16,16, 1, &
  16,17, 1, 16,18, 1, 16,21, 1, 16,22, 1, 16,23, 1, 16,24, 1, &
  16,25, 1, 16,26, 1, 17,17, 1, 17,18, 1, 17,19, 1, 17,22, 1, &
  17,23, 1, 17,24, 1, 17,26, 1, 18,18, 1, 18,19, 1, 18,20, 1, &
  18,21, 1, 18,22, 1, 18,23, 1, 18,24, 1, 18,26, 1, 19,19, 1, &
  19,23, 1, 19,26, 1, 20,22, 1, 20,23, 1, 20,24, 1, 20,25, 1, &
  20,26, 1, 21,23, 1, 21,26, 1,  2, 2, 2,  2, 5, 2,  3,10, 2, &
   3,11, 2,  3,12, 2,  3,16, 2,  3,17, 2, 54,13, 2,  4,13, 2, &
   4,14, 2,  4,15, 2,  4,18, 2,  4,19, 2,  4,20, 2,  5, 5, 2, &
   5,11, 2,  5,13, 2,  5,17, 2,  5,18, 2,  5,19, 2, 10,11, 2, &
  11,11, 2, 11,12, 2, 11,13, 2, 11,16, 2, 11,17, 2, 11,18, 2, &
  11,19, 2, 11,20, 2, 12,12, 2, 13,16, 2, 13,17, 2, 48,55, 2, &
  49,55, 2, 50,56, 2, 13,18, 2, 13,19, 2, 13,20, 2, 16,16, 2, &
  17,18, 2, 56,18, 2, 18,19, 2,  5, 5, 3,  5,12, 3, 12,12, 3, &
   8,13, 6,  9,13, 6, 10,13, 6, 11,13, 6, 12,13, 6, 12,18, 6, &
   6, 6, 7,  6, 7, 7,  6,10, 7,  6,13, 7,  6,16, 7,  6,18, 7, &
   7, 7, 7,  7,10, 7,  7,11, 7,  7,42, 7,  7,13, 7,  7,16, 7, &
   7,18, 7, 10,10, 7, 10,11, 7, 10,13, 7, 10,16, 7, 10,18, 7, &
  11,11, 7, 11,13, 7, 11,16, 7, 11,18, 7, 13,16, 7, 13,18, 7, &
  16,18, 7, 18,18, 7,  6, 6, 8,  6, 7, 8,  6,10, 8,  6,13, 8, &
   6,16, 8,  6,18, 8,  7, 7, 8,  7,10, 8,  7,11, 8,  7,42, 8, &
   7,13, 8,  7,16, 8,  7,18, 8, 10,11, 8, 11,11, 8, 11,16, 8, &
   1,13, 9,  1,18, 9,  2,13, 9,  2,18, 9,  3,13, 9,  3,18, 9, &
   4,13, 9,  4,18, 9,  5,13, 9,  5,18, 9,  6,13, 9,  6,18, 9, &
   7,13, 9,  7,18, 9, 10,13, 9, 13,16, 9, 13,17, 9, 13,18, 9, &
  13,19, 9, 13,20, 9, 18,20, 9,  6, 6,10,  6, 7,10,  6,10,10, &
   6,13,10,  6,16,10,  6,18,10,  7, 7,10,  7,10,10,  7,11,10, &
   7,13,10,  7,16,10,  7,18,10, 10,10,10, 10,11,10, 10,13,10, &
  10,16,10, 10,18,10, 11,11,10, 11,13,10, 11,16,10, 11,18,10, &
  13,16,10, 13,18,10, 16,18,10, 18,18,10,  1, 1,11,  2, 2,11, &
   3, 3,11,  4, 4,11,  5, 5,11,  6, 6,11,  7, 7,11,  8, 8,11, &
   9, 9,11, 10,10,11, 11,11,11, 12,12,11, 13,13,11, 14,14,11, &
  15,15,11, 16,16,11, 17,17,11, 18,18,11, 19,19,11, 20,20,11, &
  21,21,11, 22,22,11, 23,23,11, 24,24,11, 25,25,11, 26,26,11, &
  27,26, 1,  3,29, 2,  4,44, 2,  4,44, 1, 44,26, 1,  4,45, 9, &
   1,27, 1 ], [3, nbcc2])
real*8,parameter :: bcc2_val(nbcc2) = [ &
    0.0000D0,   0.0042D0,  -0.0753D0,  -0.0500D0,  -0.0269D0,   0.0073D0,  -0.0943D0,   0.1582D0, &
    0.0374D0,   0.0100D0,   0.1252D0,   0.1825D0,   0.0600D0,   0.0950D0,   0.0950D0,  -0.1050D0, &
    0.2579D0,   0.2500D0,   0.1500D0,   0.2300D0,   0.0900D0,   0.4263D0,   0.3500D0,   0.1540D0, &
   -0.0500D0,   0.0900D0,   0.1500D0,   0.1500D0,   0.2400D0,   0.2100D0,   0.4900D0,   0.2950D0, &
    0.0393D0,   0.0000D0,  -0.0866D0,  -0.0192D0,   0.0333D0,   0.0118D0,  -0.1098D0,   0.0820D0, &
    0.0026D0,  -0.0271D0,   0.1406D0,   0.4897D0,   0.0441D0,   0.2986D0,   0.4154D0,   0.2406D0, &
    0.4307D0,   0.4509D0,   0.2128D0,   0.0625D0,   0.1600D0,   0.1257D0,   0.2728D0,  -0.0500D0, &
    0.0000D0,   0.0693D0,   0.0302D0,   0.0839D0,  -0.0297D0,   0.1522D0,   0.0069D0,   0.0388D0, &
    0.2193D0,   0.2406D0,   0.1336D0,   0.3529D0,   0.5230D0,   0.2242D0,   0.4296D0,   0.5077D0, &
    0.1055D0,   0.1123D0,   0.1253D0,   0.2752D0,   0.1292D0,   0.0000D0,  -0.0308D0,   0.0206D0, &
   -0.0895D0,   0.0000D0,  -0.0432D0,   0.1394D0,   0.0070D0,   0.0901D0,   0.2828D0,   0.4820D0, &
    0.1826D0,   0.4319D0,   0.4840D0,   0.1115D0,   0.0486D0,   0.1106D0,   0.2601D0,   0.0928D0, &
    0.0000D0,   0.0040D0,  -0.1070D0,   0.0558D0,   0.0062D0,  -0.0543D0,   0.0520D0,   0.0798D0, &
    0.0286D0,   0.3987D0,   0.3545D0,   0.2251D0,   0.4586D0,   0.4018D0,   0.2343D0,   0.0021D0, &
    0.0899D0,   0.2338D0,   0.2886D0,  -0.0300D0,   0.0000D0,  -0.1075D0,   0.2200D0,  -0.1000D0, &
   -0.0074D0,  -0.0452D0,   0.1394D0,   0.1877D0,   0.0451D0,   0.0451D0,  -0.1000D0,   0.3270D0, &
    0.3895D0,   0.1000D0,   0.4285D0,   0.4445D0,   0.1938D0,   0.0700D0,   0.1700D0,   0.1401D0, &
    0.4230D0,   0.0180D0,   0.0000D0,   0.1929D0,   0.0799D0,   0.0635D0,   0.2190D0,   0.2100D0, &
    0.1703D0,   0.4597D0,   0.4543D0,   0.3273D0,   0.5416D0,   0.5169D0,   0.1402D0,   0.1660D0, &
    0.2312D0,   0.3528D0,   0.1369D0,   0.0000D0,  -0.0302D0,  -0.1185D0,   0.0867D0,  -0.0517D0, &
    0.2527D0,   0.2947D0,   0.0757D0,   0.3531D0,   0.3359D0,   0.1037D0,  -0.0204D0,  -0.0369D0, &
    0.0876D0,   0.1898D0,  -0.1000D0,  -0.2600D0,   0.0000D0,  -0.0327D0,   0.1326D0,   0.0235D0, &
   -0.0059D0,   0.1682D0,   0.3046D0,   0.1593D0,   0.3657D0,   0.3322D0,  -0.0155D0,  -0.0015D0, &
    0.0838D0,   0.2067D0,  -0.2000D0,   0.0800D0,  -0.0865D0,   0.0000D0,   0.1794D0,   0.0600D0, &
    0.2538D0,   0.4175D0,   0.2024D0,   0.3418D0,   0.1766D0,   0.0561D0,   0.0642D0,   0.1802D0, &
   -0.1000D0,   0.0000D0,   0.1043D0,   0.0000D0,  -0.0985D0,   0.1287D0,   0.1498D0,   0.0315D0, &
    0.1731D0,   0.2714D0,   0.1150D0,  -0.0554D0,  -0.0603D0,   0.0192D0,   0.1171D0,  -0.2444D0, &
   -0.1634D0,   0.0000D0,   0.2229D0,   0.2336D0,   0.0442D0,   0.2152D0,   0.2093D0,   0.0083D0, &
    0.0375D0,   0.0014D0,   0.0699D0,   0.1712D0,  -0.3000D0,  -0.2400D0,  -0.2100D0,   0.0000D0, &
   -0.1000D0,   0.0000D0,   0.2762D0,  -0.1072D0,   0.0592D0,  -0.2769D0,  -0.2065D0,  -0.1309D0, &
    0.0181D0,  -0.1100D0,   0.0000D0,  -0.3626D0,   0.0675D0,  -0.1976D0,  -0.3077D0,  -0.2425D0, &
   -0.3756D0,   0.0000D0,   0.2576D0,   0.2971D0,  -0.0936D0,  -0.0547D0,  -0.0260D0,   0.1105D0, &
   -0.1718D0,   0.0000D0,  -0.2350D0,  -0.4040D0,  -0.2041D0,  -0.2761D0,  -0.1970D0,  -0.1490D0, &
   -0.4588D0,  -0.0555D0,  -0.0258D0,   0.0000D0,  -0.0631D0,   0.0547D0,   0.2877D0,   0.1624D0, &
    0.2496D0,   0.6836D0,   0.2391D0,   0.2391D0,   0.1400D0,   0.2000D0,   0.2834D0,   0.4447D0, &
    0.5617D0,   0.0000D0,   0.2204D0,   0.2335D0,   0.7150D0,   0.1200D0,   0.3052D0,   0.1731D0, &
    0.0000D0,   0.0040D0,  -0.0467D0,   0.0535D0,   0.4287D0,   0.1684D0,   0.3764D0,   0.4265D0, &
    0.0000D0,   0.1315D0,   0.5000D0,   0.3500D0,   0.5000D0,   0.5000D0,   0.1583D0,   0.2450D0, &
    0.3500D0,   0.0000D0,  -0.5630D0,  -0.8500D0,   0.3295D0,   0.0000D0,   0.4150D0,   0.0000D0, &
   -0.1168D0,   0.0465D0,   0.1317D0,  -0.0817D0,  -0.0543D0,   0.1473D0,   0.0000D0,   0.0000D0, &
   -0.0750D0,  -0.1518D0,   0.2240D0,   0.1250D0,   0.0000D0,   0.0885D0,   0.2630D0,   0.0000D0, &
    0.0850D0,   0.2464D0,   0.3144D0,   0.0000D0,   0.1698D0,   0.0677D0,   0.1806D0,   0.1565D0, &
    0.0000D0,  -0.0723D0,   0.0456D0,   0.0419D0,   0.0710D0,   0.0983D0,   0.0587D0,   0.0000D0, &
    0.0000D0,   0.0000D0,  -0.0243D0,  -0.1518D0,   0.2240D0,   0.1250D0,   0.0000D0,   0.0885D0, &
    0.2630D0,   0.0000D0,   0.1294D0,   0.2464D0,   0.3144D0,   0.1698D0,   0.0000D0,   0.0456D0, &
    0.1615D0,   0.0833D0,   0.1844D0,   0.1879D0,   0.3046D0,   0.1969D0,   0.2653D0,   0.1713D0, &
    0.2549D0,   0.3281D0,   0.2797D0,   0.2541D0,   0.3370D0,   0.3476D0,   0.0400D0,   0.2354D0, &
    0.3195D0,   0.1530D0,   0.3916D0,   0.3228D0,   0.5218D0,   0.0000D0,  -0.0653D0,  -0.0243D0, &
   -0.1518D0,   0.2240D0,   0.2699D0,   0.0000D0,   0.0885D0,   0.2630D0,   0.1294D0,   0.2464D0, &
    0.3144D0,   0.0000D0,   0.1698D0,   0.0677D0,   0.1806D0,   0.1565D0,   0.0000D0,  -0.0723D0, &
    0.0456D0,   0.0419D0,   0.0710D0,   0.0983D0,   0.0587D0,   0.0000D0,   0.0000D0,   0.0000D0, &
    0.0000D0,   0.0000D0,   0.0000D0,   0.0000D0,   0.0000D0,   0.0000D0,   0.0000D0,   0.0000D0, &
    0.0000D0,   0.0000D0,   0.0000D0,   0.0000D0,   0.0000D0,   0.0000D0,   0.0000D0,   0.0000D0, &
    0.0000D0,   0.0000D0,   0.0000D0,   0.0000D0,   0.0000D0,   0.0000D0,   0.0000D0,   0.0000D0, &
   -0.2600D0,   0.4600D0,   0.1500D0,   0.0901D0,  -0.2350D0,   0.1600D0,   0.1300D0 ]

bcc_tab = 0.0D0
bcc_has = .false.
bcc_parent = 0
bcc_tint(0) = 0
bcc_tint(1:62) = tint_all(1:62)
bcc_tname(0) = "--"
bcc_tname(1:62) = tname_all(1:62)

if (ibcc_ver == 2) then
    bcc_parent(1:62) = par_abcg2(1:62)
    do k = 1, nbcc2
        t1 = bcc2_key(1, k)
        t2 = bcc2_key(2, k)
        bt = bcc2_key(3, k)
        bcc_tab(t1, t2, bt) =  bcc2_val(k)
        bcc_has(t1, t2, bt) = .true.
        bcc_tab(t2, t1, bt) = -bcc2_val(k)
        bcc_has(t2, t1, bt) = .true.
    end do
else
    do k = 1, nbcc1
        t1 = bcc1_key(1, k)
        t2 = bcc1_key(2, k)
        bt = bcc1_key(3, k)
        bcc_tab(t1, t2, bt) =  bcc1_val(k)
        bcc_has(t1, t2, bt) = .true.
        bcc_tab(t2, t1, bt) = -bcc1_val(k)
        bcc_has(t2, t1, bt) = .true.
    end do
end if
end subroutine


!!---- Classify AM1-BCC / ABCG2 ring aromaticity (AR1 = pure 6-membered
!!     aromatic rings, AR2 = planar 5- or 6-membered conjugated hetero-rings,
!!     AR3 = planar rings with exocyclic double bonds to non-ring atoms),
!!     applying Note 6 of ATOMTYPE_BCC.DEF / ATOMTYPE_ABCG2.DEF (a 5-membered
!!     ring fused to an AR1 6-membered ring, e.g. indole, is not AR2).
subroutine am1bcc_set_aromaticity(natm, eleidx, nbond, b_i, b_j, bo_kek, fchg, &
                                  maxnb, nnb, nb_atm, nb_bnd, nring, ring_len, ring_atms, maxrlen, &
                                  atm_ar1, atm_ar2, atm_ar3, ring_ar1, ring_ar2, bnd_ar12)
implicit none
integer,intent(in) :: natm, eleidx(natm), nbond, b_i(max(1, nbond)), b_j(max(1, nbond))
integer,intent(in) :: bo_kek(max(1, nbond)), fchg(natm), maxnb
integer,intent(in) :: nnb(natm), nb_atm(maxnb, natm), nb_bnd(maxnb, natm)
integer,intent(in) :: nring, maxrlen, ring_len(max(1, nring)), ring_atms(maxrlen, max(1, nring))
logical,intent(out) :: atm_ar1(natm), atm_ar2(natm), atm_ar3(natm)
logical,intent(out) :: ring_ar1(max(1, nring)), ring_ar2(max(1, nring)), bnd_ar12(max(1, nbond))
call am1bcc_set_aromaticity_ex(natm, eleidx, nbond, b_i, b_j, bo_kek, fchg, &
     maxnb, nnb, nb_atm, nb_bnd, nring, ring_len, ring_atms, maxrlen, &
     .true., atm_ar1, atm_ar2, atm_ar3, ring_ar1, ring_ar2, bnd_ar12)
end subroutine

subroutine am1bcc_set_aromaticity_ex(natm, eleidx, nbond, b_i, b_j, bo_kek, fchg, &
                                     maxnb, nnb, nb_atm, nb_bnd, nring, ring_len, ring_atms, maxrlen, &
                                     suppress_fused_5ring, atm_ar1, atm_ar2, atm_ar3, ring_ar1, ring_ar2, bnd_ar12)
implicit none
integer,intent(in) :: natm, eleidx(natm), nbond, b_i(max(1, nbond)), b_j(max(1, nbond))
integer,intent(in) :: bo_kek(max(1, nbond)), fchg(natm), maxnb
integer,intent(in) :: nnb(natm), nb_atm(maxnb, natm), nb_bnd(maxnb, natm)
integer,intent(in) :: nring, maxrlen, ring_len(max(1, nring)), ring_atms(maxrlen, max(1, nring))
logical,intent(in) :: suppress_fused_5ring
logical,intent(out) :: atm_ar1(natm), atm_ar2(natm), atm_ar3(natm)
logical,intent(out) :: ring_ar1(max(1, nring)), ring_ar2(max(1, nring)), bnd_ar12(max(1, nbond))

integer :: r, r2, j, k, u, v, nxt, e, rlen, ndbl_in, ndonor, nshared, zu, du, n_pi_atm
logical :: has_exo_dbl, all_ar1_ok, all_sp2, is_donor
logical,allocatable :: in_any_ring(:), in_this_ring(:), has_in_dbl(:), ring_ar3(:)

atm_ar1 = .false.; atm_ar2 = .false.; atm_ar3 = .false.
ring_ar1 = .false.; ring_ar2 = .false.
bnd_ar12 = .false.
if (nring <= 0 .or. nbond <= 0) return

allocate(in_any_ring(natm), in_this_ring(natm), has_in_dbl(natm), ring_ar3(max(1, nring)))
ring_ar3 = .false.

in_any_ring = .false.
do r = 1, nring
    do j = 1, ring_len(r)
        in_any_ring(ring_atms(j, r)) = .true.
    end do
end do

! Track atoms that participate in at least one endocyclic double bond (in any ring)
has_in_dbl = .false.
do r = 1, nring
    rlen = ring_len(r)
    do j = 1, rlen
        u = ring_atms(j, r)
        if (j == rlen) then
            nxt = ring_atms(1, r)
        else
            nxt = ring_atms(j + 1, r)
        end if
        do k = 1, nnb(u)
            if (nb_atm(k, u) == nxt) then
                if (bo_kek(nb_bnd(k, u)) == 2) then
                    has_in_dbl(u) = .true.
                    has_in_dbl(nxt) = .true.
                end if
                exit
            end if
        end do
    end do
end do

! Pass 1: Identify pure 6-membered AR1 rings, planar conjugated AR2 rings, and AR3 rings
do r = 1, nring
    rlen = ring_len(r)
    if (rlen /= 5 .and. rlen /= 6) cycle

    in_this_ring = .false.
    do j = 1, rlen
        in_this_ring(ring_atms(j, r)) = .true.
    end do

    has_exo_dbl = .false.
    all_sp2 = .true.
    all_ar1_ok = .true.
    ndbl_in = 0
    ndonor = 0
    n_pi_atm = 0

    do j = 1, rlen
        u = ring_atms(j, r)
        zu = eleidx(u)
        du = nnb(u)
        if (j == rlen) then
            nxt = ring_atms(1, r)
        else
            nxt = ring_atms(j + 1, r)
        end if

        ! Check endocyclic bond u-nxt
        do k = 1, nnb(u)
            if (nb_atm(k, u) == nxt) then
                e = nb_bnd(k, u)
                if (bo_kek(e) == 2) ndbl_in = ndbl_in + 1
                if (bo_kek(e) == 3) then
                    all_sp2 = .false.
                    all_ar1_ok = .false.
                end if
                exit
            end if
        end do

        ! Check for exocyclic double bond to a non-ring atom
        do k = 1, nnb(u)
            v = nb_atm(k, u)
            if (in_this_ring(v)) cycle
            if (bo_kek(nb_bnd(k, u)) == 2 .and. (.not. in_any_ring(v))) then
                has_exo_dbl = .true.
            end if
        end do

        ! Check general planar sp2 / lone-pair suitability
        if (.not. ((zu == 6 .and. du == 3) .or. &
                   (zu == 7 .and. (du == 2 .or. du == 3)) .or. &
                   (zu == 8 .and. du == 2) .or. &
                   (zu == 15 .and. (du == 2 .or. du == 3)) .or. &
                   (zu == 16 .and. du == 2))) then
            all_sp2 = .false.
        end if

        ! Check AR1 6-ring atom suitability (each atom contributes 1 pi electron)
        if (.not. (((zu == 6 .and. du == 3) .or. &
                    (zu == 7 .and. du == 2 .and. fchg(u) == 0) .or. &
                    (zu == 7 .and. du == 3 .and. fchg(u) == 1) .or. &
                    (zu == 8 .and. du == 2 .and. fchg(u) == 1) .or. &
                    (zu == 15 .and. du == 2 .and. fchg(u) == 0) .or. &
                    (zu == 16 .and. du == 2 .and. fchg(u) == 1)) .and. has_in_dbl(u))) then
            all_ar1_ok = .false.
        end if

        ! Count 2-pi-electron heteroatom donors for AR2 rings
        is_donor = (zu == 7 .and. du == 3 .and. fchg(u) == 0) .or. &
                   (zu == 7 .and. du == 2 .and. fchg(u) == -1) .or. &
                   (zu == 8 .and. du == 2 .and. fchg(u) == 0) .or. &
                   (zu == 16 .and. du == 2 .and. fchg(u) == 0) .or. &
                   (zu == 15 .and. du == 3 .and. fchg(u) == 0) .or. &
                   (zu == 6 .and. du == 3 .and. fchg(u) == -1)
        if (is_donor .and. (.not. has_in_dbl(u))) ndonor = ndonor + 1
        if (has_in_dbl(u)) n_pi_atm = n_pi_atm + 1
    end do

    if (.not. all_sp2) cycle

    if (has_exo_dbl) then
        ring_ar3(r) = .true.
    else if (rlen == 6 .and. all_ar1_ok .and. ndbl_in >= 2) then
        ring_ar1(r) = .true.
    else if (((rlen == 5 .or. rlen == 6) .and. ndbl_in >= 2 .and. ndonor >= 1) .or. &
             ((.not. suppress_fused_5ring) .and. rlen == 5 .and. ndbl_in >= 1 .and. &
              ndonor >= 1 .and. n_pi_atm >= 4)) then
        ring_ar2(r) = .true.
    end if
end do

! Pass 2: Enforce Note 6 of ATOMTYPE_BCC.DEF / ATOMTYPE_ABCG2.DEF when suppress_fused_5ring=.true.
if (suppress_fused_5ring) then
do r = 1, nring
    if (.not. ring_ar2(r)) cycle
    if (ring_len(r) /= 5) cycle
    do r2 = 1, nring
        if (.not. ring_ar1(r2)) cycle
        if (ring_len(r2) /= 6) cycle
        nshared = 0
        do j = 1, 5
            u = ring_atms(j, r)
            do k = 1, 6
                if (ring_atms(k, r2) == u) then
                    nshared = nshared + 1
                    exit
                end if
            end do
        end do
        if (nshared >= 2) then
            ring_ar2(r) = .false.
            exit
        end if
    end do
end do
end if

! Mark aromatic atoms and aromatic bonds from surviving AR1 and AR2 rings
do r = 1, nring
    rlen = ring_len(r)
    if (ring_ar3(r)) then
        do j = 1, rlen
            atm_ar3(ring_atms(j, r)) = .true.
        end do
    end if
    if (ring_ar1(r)) then
        do j = 1, rlen
            atm_ar1(ring_atms(j, r)) = .true.
        end do
    end if
    if (ring_ar2(r)) then
        do j = 1, rlen
            atm_ar2(ring_atms(j, r)) = .true.
        end do
    end if
    if (ring_ar1(r) .or. ring_ar2(r)) then
        do j = 1, rlen
            u = ring_atms(j, r)
            if (j == rlen) then
                nxt = ring_atms(1, r)
            else
                nxt = ring_atms(j + 1, r)
            end if
            do k = 1, nnb(u)
                if (nb_atm(k, u) == nxt) then
                    bnd_ar12(nb_bnd(k, u)) = .true.
                    exit
                end if
            end do
        end do
    end if
end do
deallocate(in_any_ring, in_this_ring, has_in_dbl, ring_ar3)
end subroutine


!!---- Assign AM1-BCC / ABCG2 bond type codes:
!!       1 = single, 2 = double, 3 = triple,
!!       6 = dative (semi-polar N+-O- / N+-S- such as amine/pyridine/nitrile N-oxide),
!!       7 = aromatic single, 8 = aromatic double,
!!       9 = delocalized or formally charged single bond to terminal O/S
!!           (carboxylate, nitro/nitrate, alkoxide/phenoxide/thiolate, phosphate/sulfonate/sulfate).
subroutine am1bcc_assign_bond_types(natm, eleidx, nbond, b_i, b_j, bo_kek, fchg, &
                                    maxnb, nnb, nb_atm, nb_bnd, bnd_ar12, bcc_btype)
implicit none
integer,intent(in) :: natm, eleidx(natm), nbond, b_i(nbond), b_j(nbond)
integer,intent(in) :: bo_kek(nbond), fchg(natm), maxnb
integer,intent(in) :: nnb(natm), nb_atm(maxnb, natm), nb_bnd(maxnb, natm)
logical,intent(in) :: bnd_ar12(nbond)
integer,intent(out) :: bcc_btype(nbond)

integer :: u, k, v, e, zu, n_neg_os, n_dbl_os, term_e(8), n_term_os

! Default to Kekule bond order (1, 2, 3), upgrading AR1/AR2 ring bonds to 7/8
do e = 1, nbond
    if (bnd_ar12(e)) then
        if (bo_kek(e) == 2) then
            bcc_btype(e) = 8
        else
            bcc_btype(e) = 7
        end if
    else
        bcc_btype(e) = bo_kek(e)
    end if
end do

! Detect dative (6) and delocalized/charged (9) bonds to terminal O/S atoms
do u = 1, natm
    zu = eleidx(u)
    if (zu /= 6 .and. zu /= 7 .and. zu /= 15 .and. zu /= 16) cycle

    n_neg_os = 0
    n_dbl_os = 0
    n_term_os = 0
    do k = 1, nnb(u)
        v = nb_atm(k, u)
        e = nb_bnd(k, u)
        if ((eleidx(v) == 8 .or. eleidx(v) == 16) .and. nnb(v) == 1) then
            if (n_term_os < 8) then
                n_term_os = n_term_os + 1
                term_e(n_term_os) = e
            end if
            if (bo_kek(e) == 1 .and. fchg(v) == -1) then
                n_neg_os = n_neg_os + 1
            else if (bo_kek(e) == 2) then
                n_dbl_os = n_dbl_os + 1
            end if
        end if
    end do
    if (n_term_os == 0) cycle

    ! Case 1: Dative N+-O- / N+-S- bond (e.g. amine N-oxide, pyridine N-oxide, nitrile N-oxide)
    if (zu == 7 .and. fchg(u) == 1 .and. n_neg_os == 1 .and. n_dbl_os == 0) then
        bcc_btype(term_e(1)) = 6
    ! Case 2: Delocalized or negatively charged terminal O/S (carboxylate, nitro, alkoxide,
    ! phenoxide, thiolate, anionic phosphates, sulfonates, sulfates, sulfinates)
    else if (n_neg_os >= 1 .or. (zu == 7 .and. n_dbl_os >= 2)) then
        do k = 1, n_term_os
            bcc_btype(term_e(k)) = 9
        end do
    end if
end do
end subroutine


!!---- Assign dense atom type IDs (1..26 for classic Jakalian 2002 / ATOMTYPE_BCC.DEF
!!     when ibcc_ver=1; 1..62 for full AmberTools 26 ATOMTYPE_ABCG2.DEF when ibcc_ver=2).
!!     Non-BCC elements (e.g. B, Al, Zn, Na, Mg) receive type ID 0.
subroutine am1bcc_assign_atom_types_ver(ibcc_ver, natm, eleidx, nbond, bcc_btype, &
                                        maxnb, nnb, nb_atm, nb_bnd, nring, ring_len, ring_atms, maxrlen, &
                                        atm_ar1, atm_ar2, atm_ar3, bcc_tid)
implicit none
integer,intent(in) :: ibcc_ver, natm, eleidx(natm), nbond
integer,intent(in) :: bcc_btype(max(1, nbond)), maxnb
integer,intent(in) :: nnb(natm), nb_atm(maxnb, natm), nb_bnd(maxnb, natm)
integer,intent(in) :: nring, maxrlen, ring_len(max(1, nring)), ring_atms(maxrlen, max(1, nring))
logical,intent(in) :: atm_ar1(natm), atm_ar2(natm), atm_ar3(natm)
integer,intent(out) :: bcc_tid(natm)

! Dense type IDs matching am1bcc_load_params_ver (1..26 classic, 27..62 ABCG2)
integer,parameter :: T11= 1, T12= 2, T13= 3, T14= 4, T15= 5, T16= 6, T17= 7
integer,parameter :: T21= 8, T22= 9, T23=10, T24=11, T25=12
integer,parameter :: T31=13, T32=14, T33=15, T41=16, T42=17
integer,parameter :: T51=18, T52=19, T53=20, T61=21
integer,parameter :: T71=22, T72=23, T73=24, T74=25, T91=26
integer,parameter :: T2X=27, T2F=28, T2Y=29, T20=30, T2W=31, T2V=32, T2U=33, T2T=34
integer,parameter :: T2A=35, T2B=36, T2C=37, T2D=38, T2E=39, T29=40, T28=41, T27=42, T26=43
integer,parameter :: T3X=44, T3Y=45, T30=46, T34=47, T3F=48, T3P=49, T3Q=50, T3S=51
integer,parameter :: T1A=54, T43=55, T44=56, T50=57, T54=58
integer,parameter :: T7X=59, T7Y=60, T7Z=61, T7W=62

integer :: u, v, w, w1, w2, c1, c2, c3, o2, o3, x1, x2, a1, a2
integer :: k, k2, k3, k4, k5, r, j, zu, du, bt
integer :: n_o1, n_sb, n_db, n_SB_strict, n_DB_strict, n_n2_r5, n_ar1_c, n_co, n_cs, n_o2c4
integer,allocatable :: nh_atm(:)
logical,allocatable :: in_rg(:), in_rg3(:), in_rg5(:), in_rg6(:)
logical,allocatable :: ar12(:), ar23(:), has_db_atm(:)
logical :: matched, has_s1, has_o1, has_ar1c

allocate(nh_atm(natm), in_rg(natm), in_rg3(natm), in_rg5(natm), in_rg6(natm))
allocate(ar12(natm), ar23(natm), has_db_atm(natm))
bcc_tid = 0
in_rg = .false.; in_rg3 = .false.; in_rg5 = .false.; in_rg6 = .false.
do r = 1, nring
    if (ring_len(r) >= 3 .and. ring_len(r) <= 9) then
        do j = 1, ring_len(r)
            u = ring_atms(j, r)
            in_rg(u) = .true.
            if (ring_len(r) == 3) in_rg3(u) = .true.
            if (ring_len(r) == 5) in_rg5(u) = .true.
            if (ring_len(r) == 6) in_rg6(u) = .true.
        end do
    end if
end do

ar12(:) = atm_ar1(:) .or. atm_ar2(:)
ar23(:) = atm_ar2(:) .or. atm_ar3(:)
nh_atm = 0
has_db_atm = .false.
do u = 1, natm
    do k = 1, nnb(u)
        if (eleidx(nb_atm(k, u)) == 1) nh_atm(u) = nh_atm(u) + 1
        bt = bcc_btype(nb_bnd(k, u))
        if (bt == 2 .or. bt == 8) has_db_atm(u) = .true.
    end do
end do

do u = 1, natm
    zu = eleidx(u)
    du = nnb(u)
    select case (zu)

    ! ---- Hydrogen & Silicon ----
    case (1)
        bcc_tid(u) = T91
    case (14)
        bcc_tid(u) = T61

    ! ---- Halogens (71..74; ABCG2 adds 7X/7Y/7Z/7W for polyhalo sp3 carbons) ----
    case (9)
        bcc_tid(u) = T71
        if (ibcc_ver == 2 .and. du == 1 .and. nh_atm(u) == 0) then
            v = nb_atm(1, u)
            if (eleidx(v) == 6 .and. nnb(v) == 4 .and. count_nbr_zd(v, u, 9, 1) >= 1) bcc_tid(u) = T7X
        end if
    case (17)
        bcc_tid(u) = T72
        if (ibcc_ver == 2 .and. du == 1 .and. nh_atm(u) == 0) then
            v = nb_atm(1, u)
            if (eleidx(v) == 6 .and. nnb(v) == 4 .and. count_nbr_zd(v, u, 17, 1) >= 2) bcc_tid(u) = T7Y
        end if
    case (35)
        bcc_tid(u) = T73
        if (ibcc_ver == 2 .and. du == 1 .and. nh_atm(u) == 0) then
            v = nb_atm(1, u)
            if (eleidx(v) == 6 .and. nnb(v) == 4 .and. count_nbr_zd(v, u, 35, 1) >= 2) bcc_tid(u) = T7Z
        end if
    case (53)
        bcc_tid(u) = T74
        if (ibcc_ver == 2 .and. du == 1 .and. nh_atm(u) == 0) then
            v = nb_atm(1, u)
            if (eleidx(v) == 6 .and. nnb(v) == 4 .and. count_nbr_zd(v, u, 53, 1) >= 2) bcc_tid(u) = T7W
        end if

    ! ---- Carbon (11..17; ABCG2 adds 1A for Ph-C(=O/S)-Ph) ----
    case (6)
        if (du == 4) then
            bcc_tid(u) = T11
        else if (du == 2 .or. du == 1) then
            bcc_tid(u) = T15
        else if (du == 3) then
            if (ar12(u)) then
                matched = .false.
                do k = 1, du
                    v = nb_atm(k, u)
                    if (ar12(v) .and. ((eleidx(v) == 8 .and. nnb(v) == 2) .or. &
                                       (eleidx(v) == 7 .and. nnb(v) == 2))) then
                        matched = .true.; exit
                    end if
                end do
                if (matched) then
                    bcc_tid(u) = T17
                else
                    bcc_tid(u) = T16
                end if
            else
                ! Check carbonyl / thiocarbonyl / carboxylate (1A or 14)
                matched = .false.
                n_ar1_c = 0
                do k = 1, du
                    v = nb_atm(k, u)
                    if ((eleidx(v) == 8 .or. eleidx(v) == 16) .and. nnb(v) == 1) matched = .true.
                    if (eleidx(v) == 6 .and. nnb(v) == 3 .and. atm_ar1(v)) n_ar1_c = n_ar1_c + 1
                end do
                if (matched) then
                    if (ibcc_ver == 2 .and. n_ar1_c >= 2) then
                        bcc_tid(u) = T1A
                    else
                        bcc_tid(u) = T14
                    end if
                else
                    ! Check imine / guanidinium / phosphaalkene (13)
                    matched = .false.
                    do k = 1, du
                        v = nb_atm(k, u)
                        bt = bcc_btype(nb_bnd(k, u))
                        if ((bt == 2 .or. bt == 8) .and. &
                            (eleidx(v) == 7 .or. eleidx(v) == 15) .and. &
                            (nnb(v) >= 2 .and. nnb(v) <= 4)) then
                            matched = .true.; exit
                        end if
                    end do
                    if (matched) then
                        bcc_tid(u) = T13
                    else
                        bcc_tid(u) = T12
                    end if
                end if
            end if
        else
            bcc_tid(u) = T11
        end if

    ! ---- Phosphorus (41, 42; ABCG2 adds 43, 44) ----
    case (15)
        if (du == 4) then
            if (ibcc_ver == 2) then
                has_s1 = .false.; has_o1 = .false.; has_ar1c = .false.
                do k = 1, du
                    v = nb_atm(k, u)
                    if (eleidx(v) == 16 .and. nnb(v) == 1) has_s1 = .true.
                    if (eleidx(v) == 8  .and. nnb(v) == 1) has_o1 = .true.
                    if (eleidx(v) == 6  .and. nnb(v) == 3 .and. atm_ar1(v)) has_ar1c = .true.
                end do
                if (has_s1 .and. has_ar1c) then
                    bcc_tid(u) = T44
                else if (has_s1 .or. has_o1) then
                    bcc_tid(u) = T43
                else
                    bcc_tid(u) = T42
                end if
            else
                bcc_tid(u) = T42
            end if
        else if (du == 3 .and. has_db_atm(u)) then
            bcc_tid(u) = T42
        else
            bcc_tid(u) = T41
        end if

    ! ---- Oxygen (31..33; ABCG2 adds 3F, 3P, 3Q, 3S, 3X, 3Y, 30, 34) ----
    case (8)
        bcc_tid(u) = T31
        if (du == 1) then
            v = nb_atm(1, u)
            ! 33: (C3[RG](O2)) or (C3[RG](N3))
            if (eleidx(v) == 6 .and. nnb(v) == 3 .and. in_rg(v)) then
                if (has_nbr_zd(v, u, 8, 2) .or. has_nbr_zd(v, u, 7, 3)) bcc_tid(u) = T33
            end if
            ! ABCG2 3F: (P4(F1))
            if (bcc_tid(u) == T31 .and. ibcc_ver == 2 .and. eleidx(v) == 15 .and. nnb(v) == 4) then
                if (has_nbr_zd(v, u, 9, 1)) bcc_tid(u) = T3F
            end if
            ! ABCG2 3X (acid C=O): (C3(O(H)))
            if (bcc_tid(u) == T31 .and. ibcc_ver == 2 .and. eleidx(v) == 6 .and. nnb(v) == 3) then
                do k = 1, nnb(v)
                    w = nb_atm(k, v)
                    if (w == u) cycle
                    if (eleidx(w) == 8 .and. nh_atm(w) >= 1) then
                        bcc_tid(u) = T3X; exit
                    end if
                end do
            end if
            ! ABCG2 3Y (carboxylate C-O-): (C3(O1))
            if (bcc_tid(u) == T31 .and. ibcc_ver == 2 .and. eleidx(v) == 6 .and. nnb(v) == 3) then
                if (has_nbr_zd(v, u, 8, 1)) bcc_tid(u) = T3Y
            end if
            ! 32 (ester carbonyl C=O): (C3(O2))
            if (bcc_tid(u) == T31 .and. eleidx(v) == 6 .and. nnb(v) == 3) then
                if (has_nbr_zd(v, u, 8, 2)) bcc_tid(u) = T32
            end if
        else if (du == 2 .and. ibcc_ver == 2) then
            ! 3P: (P4(O1))
            do k = 1, 2
                v = nb_atm(k, u)
                if (eleidx(v) == 15 .and. nnb(v) == 4 .and. has_nbr_zd(v, u, 8, 1)) then
                    bcc_tid(u) = T3P; exit
                end if
            end do
            ! 3Q: (P4(S1))
            if (bcc_tid(u) == T31) then
                do k = 1, 2
                    v = nb_atm(k, u)
                    if (eleidx(v) == 15 .and. nnb(v) == 4 .and. has_nbr_zd(v, u, 16, 1)) then
                        bcc_tid(u) = T3Q; exit
                    end if
                end do
            end if
            ! 3S: nH=1, (S4(O1)(O1)(O2))
            if (bcc_tid(u) == T31 .and. nh_atm(u) == 1) then
                do k = 1, 2
                    v = nb_atm(k, u)
                    if (eleidx(v) == 16 .and. nnb(v) == 4) then
                        if (count_nbr_zd(v, u, 8, 1) >= 2 .and. count_nbr_zd(v, u, 8, 2) >= 1) then
                            bcc_tid(u) = T3S; exit
                        end if
                    end if
                end do
            end if
            ! 3X (acid -OH): nH=1, (C3(O1))
            if (bcc_tid(u) == T31 .and. nh_atm(u) == 1) then
                do k = 1, 2
                    v = nb_atm(k, u)
                    if (is_c3_xa1(v, u, 8)) then
                        bcc_tid(u) = T3X; exit
                    end if
                end do
            end if
            ! 30 (poly-alcohol / alkoxy-alcohol -OH): nH=1, (C4(C4(O2(C4)))) or (C4(C4(O2(H),C4(O2(H)))))
            if (bcc_tid(u) == T31 .and. nh_atm(u) == 1) then
                matched = .false.
                do k = 1, 2
                    c1 = nb_atm(k, u)
                    if (eleidx(c1) /= 6 .or. nnb(c1) /= 4) cycle
                    do k2 = 1, nnb(c1)
                        c2 = nb_atm(k2, c1)
                        if (c2 == u) cycle
                        if (eleidx(c2) /= 6 .or. nnb(c2) /= 4) cycle
                        ! Rule 67: (C4(C4(O2(C4))))
                        do k3 = 1, nnb(c2)
                            o2 = nb_atm(k3, c2)
                            if (o2 == c1 .or. o2 == u) cycle
                            if (eleidx(o2) /= 8 .or. nnb(o2) /= 2) cycle
                            do k4 = 1, nnb(o2)
                                c3 = nb_atm(k4, o2)
                                if (c3 == c2 .or. c3 == c1 .or. c3 == u) cycle
                                if (eleidx(c3) == 6 .and. nnb(c3) == 4) then
                                    matched = .true.; exit
                                end if
                            end do
                            if (matched) exit
                        end do
                        if (matched) exit
                        ! Rule 68: (C4(C4(O2(H),C4(O2(H)))))
                        do k3 = 1, nnb(c2)
                            o2 = nb_atm(k3, c2)
                            if (o2 == c1 .or. o2 == u) cycle
                            if (eleidx(o2) /= 8 .or. nnb(o2) /= 2 .or. nh_atm(o2) < 1) cycle
                            do k4 = 1, nnb(c2)
                                c3 = nb_atm(k4, c2)
                                if (c3 == c1 .or. c3 == u .or. c3 == o2) cycle
                                if (eleidx(c3) /= 6 .or. nnb(c3) /= 4) cycle
                                do k5 = 1, nnb(c3)
                                    o3 = nb_atm(k5, c3)
                                    if (o3 == c2 .or. o3 == c1 .or. o3 == u .or. o3 == o2) cycle
                                    if (eleidx(o3) == 8 .and. nnb(o3) == 2 .and. nh_atm(o3) >= 1) then
                                        matched = .true.; exit
                                    end if
                                end do
                                if (matched) exit
                            end do
                            if (matched) exit
                        end do
                        if (matched) exit
                    end do
                    if (matched) exit
                end do
                if (matched) bcc_tid(u) = T30
            end if
            ! 34 (orthoester -O-C(OC)-O-C-): (C4(O2(C4),O2(C4)))
            if (bcc_tid(u) == T31) then
                do k = 1, 2
                    c1 = nb_atm(k, u)
                    if (eleidx(c1) /= 6 .or. nnb(c1) /= 4) cycle
                    n_o2c4 = 0
                    do k2 = 1, nnb(c1)
                        o2 = nb_atm(k2, c1)
                        if (o2 == u) cycle
                        if (eleidx(o2) /= 8 .or. nnb(o2) /= 2) cycle
                        do k3 = 1, nnb(o2)
                            c2 = nb_atm(k3, o2)
                            if (c2 == c1 .or. c2 == u) cycle
                            if (eleidx(c2) == 6 .and. nnb(c2) == 4) then
                                n_o2c4 = n_o2c4 + 1; exit
                            end if
                        end do
                    end do
                    if (n_o2c4 >= 2) then
                        bcc_tid(u) = T34; exit
                    end if
                end do
            end if
        end if

    ! ---- Nitrogen (21..25; ABCG2 adds 2X,2Y,2W,2V,2U,2T,20,2F,2A..2E,29,28,27,26) ----
    case (7)
        if (du == 4) then
            if (ibcc_ver == 2) then
                bcc_tid(u) = T2X
            else
                bcc_tid(u) = T21
            end if
        else if (du == 1) then
            bcc_tid(u) = T25
        else if (du == 3) then
            ! ABCG2 2Y (guanidinium/arginine double-bonded N): [db] (C3(N3,N3))
            if (ibcc_ver == 2 .and. has_db_atm(u)) then
                do k = 1, du
                    v = nb_atm(k, u)
                    if (eleidx(v) == 6 .and. nnb(v) == 3 .and. count_nbr_zd(v, u, 7, 3) >= 2) then
                        bcc_tid(u) = T2Y; exit
                    end if
                end do
            end if

            ! 23: [AR1.AR2]
            if (bcc_tid(u) == 0 .and. ar12(u)) bcc_tid(u) = T23

            ! ABCG2 2W / 2V / 2U: [AR2.AR3] cyclic imide / lactam / nucleobase N3
            if (bcc_tid(u) == 0 .and. ibcc_ver == 2 .and. ar23(u)) then
                n_co = 0; n_cs = 0
                do k = 1, du
                    v = nb_atm(k, u)
                    if (is_c3_xa1(v, u, 8))  n_co = n_co + 1
                    if (is_c3_xa1(v, u, 16)) n_cs = n_cs + 1
                end do
                if (n_co >= 2 .or. n_cs >= 2) then
                    bcc_tid(u) = T2W
                else
                    ! Check 2V: (C3(O1,C3)) or (C3(S1,C3))
                    matched = .false.
                    do k = 1, du
                        v = nb_atm(k, u)
                        if (eleidx(v) == 6 .and. nnb(v) == 3) then
                            if ((has_nbr_zd(v, u, 8, 1) .or. has_nbr_zd(v, u, 16, 1)) .and. &
                                has_nbr_zd(v, u, 6, 3)) then
                                matched = .true.; exit
                            end if
                        end if
                    end do
                    if (matched) then
                        bcc_tid(u) = T2V
                    else if (n_co >= 1 .or. n_cs >= 1) then
                        bcc_tid(u) = T2U
                    end if
                end if
            end if

            ! ABCG2 2T (anilide Ph-N-C(=O)): (C3(O1),C3[AR1])
            if (bcc_tid(u) == 0 .and. ibcc_ver == 2) then
                matched = .false.
                do k = 1, du
                    v = nb_atm(k, u)
                    if (.not. is_c3_xa1(v, u, 8)) cycle
                    do k2 = 1, du
                        if (k2 == k) cycle
                        w = nb_atm(k2, u)
                        if (eleidx(w) == 6 .and. nnb(w) == 3 .and. atm_ar1(w)) then
                            matched = .true.; exit
                        end if
                    end do
                    if (matched) exit
                end do
                if (matched) bcc_tid(u) = T2T
            end if

            ! 22 (amide / thioamide N3): (C3(O1)) or (C3(S1))
            if (bcc_tid(u) == 0) then
                do k = 1, du
                    v = nb_atm(k, u)
                    if (is_c3_xa1(v, u, 8) .or. is_c3_xa1(v, u, 16)) then
                        bcc_tid(u) = T22; exit
                    end if
                end do
            end if

            ! 20 (ABCG2) / 23 (classic) for nitro / nitrate: (O1,O1)
            if (bcc_tid(u) == 0) then
                n_o1 = 0
                do k = 1, du
                    v = nb_atm(k, u)
                    if (eleidx(v) == 8 .and. nnb(v) == 1) n_o1 = n_o1 + 1
                end do
                if (n_o1 >= 2) then
                    if (ibcc_ver == 2) then
                        bcc_tid(u) = T20
                    else
                        bcc_tid(u) = T23
                    end if
                end if
            end if

            ! 23 sub-rules: guanidinium/amidinium, indole/isoindole fused 5-ring, or [db]
            if (bcc_tid(u) == 0) then
                matched = .false.
                ! (a) (C3(N3[db])), (N2(N3[db])), (P2(N3[db]))
                do k = 1, du
                    v = nb_atm(k, u)
                    if ((eleidx(v) == 6 .and. nnb(v) == 3) .or. &
                        (eleidx(v) == 7 .and. nnb(v) == 2) .or. &
                        (eleidx(v) == 15 .and. nnb(v) == 2)) then
                        do k2 = 1, nnb(v)
                            w = nb_atm(k2, v)
                            if (w == u) cycle
                            if (eleidx(w) == 7 .and. nnb(w) == 3 .and. has_db_atm(w)) then
                                matched = .true.; exit
                            end if
                        end do
                    end if
                    if (matched) exit
                end do
                ! (b) Indole-like: (XX[AR1.AR2]<a1>,XB(XB(XX[AR1.AR2]<a2>))) a1:a2:any
                if (.not. matched) then
                    do k = 1, du
                        a1 = nb_atm(k, u)
                        if (.not. (is_xx(eleidx(a1)) .and. ar12(a1))) cycle
                        do k2 = 1, du
                            if (k2 == k) cycle
                            x1 = nb_atm(k2, u)
                            if (.not. is_xb(eleidx(x1), nnb(x1))) cycle
                            do k3 = 1, nnb(x1)
                                x2 = nb_atm(k3, x1)
                                if (x2 == u .or. x2 == a1) cycle
                                if (.not. is_xb(eleidx(x2), nnb(x2))) cycle
                                do k4 = 1, nnb(x2)
                                    a2 = nb_atm(k4, x2)
                                    if (a2 == x1 .or. a2 == u .or. a2 == a1) cycle
                                    if (is_xx(eleidx(a2)) .and. ar12(a2) .and. are_bonded(a1, a2)) then
                                        matched = .true.; exit
                                    end if
                                end do
                                if (matched) exit
                            end do
                            if (matched) exit
                        end do
                        if (matched) exit
                    end do
                end if
                ! (c) Isoindole-like: (XB(XX[AR1.AR2]<a1>),XB(XX[AR1.AR2]<a2>)) a1:a2:any
                if (.not. matched) then
                    do k = 1, du
                        x1 = nb_atm(k, u)
                        if (.not. is_xb(eleidx(x1), nnb(x1))) cycle
                        do k2 = k + 1, du
                            x2 = nb_atm(k2, u)
                            if (.not. is_xb(eleidx(x2), nnb(x2))) cycle
                            do k3 = 1, nnb(x1)
                                a1 = nb_atm(k3, x1)
                                if (a1 == u .or. a1 == x2) cycle
                                if (.not. (is_xx(eleidx(a1)) .and. ar12(a1))) cycle
                                do k4 = 1, nnb(x2)
                                    a2 = nb_atm(k4, x2)
                                    if (a2 == u .or. a2 == x1 .or. a2 == a1) cycle
                                    if (is_xx(eleidx(a2)) .and. ar12(a2) .and. are_bonded(a1, a2)) then
                                        matched = .true.; exit
                                    end if
                                end do
                                if (matched) exit
                            end do
                            if (matched) exit
                        end do
                        if (matched) exit
                    end do
                end if
                ! (d) Any 3-coord N with a double bond
                if (.not. matched) matched = has_db_atm(u)
                if (matched) bcc_tid(u) = T23
            end if

            ! ABCG2 2F (amino-anthraquinone): (C3[AR1](C3[AR1]([C3[AR1](]C3(O1,C3[AR1])[)])))
            if (bcc_tid(u) == 0 .and. ibcc_ver == 2) then
                matched = .false.
                do k = 1, du
                    c1 = nb_atm(k, u)
                    if (eleidx(c1) /= 6 .or. nnb(c1) /= 3 .or. (.not. atm_ar1(c1))) cycle
                    do k2 = 1, nnb(c1)
                        c2 = nb_atm(k2, c1)
                        if (c2 == u) cycle
                        if (eleidx(c2) /= 6 .or. nnb(c2) /= 3 .or. (.not. atm_ar1(c2))) cycle
                        do k3 = 1, nnb(c2)
                            c3 = nb_atm(k3, c2)
                            if (c3 == c1 .or. c3 == u) cycle
                            ! 3-bond path (line 95)
                            if (is_c3_co_ar1(c3, c2)) then
                                matched = .true.; exit
                            end if
                            ! 4-bond path (line 94)
                            if (eleidx(c3) == 6 .and. nnb(c3) == 3 .and. atm_ar1(c3)) then
                                do k4 = 1, nnb(c3)
                                    w = nb_atm(k4, c3)
                                    if (w == c2 .or. w == c1 .or. w == u) cycle
                                    if (is_c3_co_ar1(w, c3)) then
                                        matched = .true.; exit
                                    end if
                                end do
                            end if
                            if (matched) exit
                        end do
                        if (matched) exit
                    end do
                    if (matched) exit
                end do
                if (matched) bcc_tid(u) = T2F
            end if

            ! Default 3-coord N -> 21
            if (bcc_tid(u) == 0) bcc_tid(u) = T21

        else if (du == 2) then
            n_sb = 0; n_db = 0; n_SB_strict = 0; n_DB_strict = 0
            do k = 1, 2
                bt = bcc_btype(nb_bnd(k, u))
                if (bt == 1) n_SB_strict = n_SB_strict + 1
                if (bt == 2) n_DB_strict = n_DB_strict + 1
                if (bt == 1 .or. bt == 6 .or. bt == 7 .or. bt == 9) n_sb = n_sb + 1
                if (bt == 2 .or. bt == 8) n_db = n_db + 1
            end do
            if (n_sb == 2) then
                if (is_c3_xa1(nb_atm(1, u), u, 8) .or. is_c3_xa1(nb_atm(1, u), u, 16) .or. &
                    is_c3_xa1(nb_atm(2, u), u, 8) .or. is_c3_xa1(nb_atm(2, u), u, 16)) then
                    bcc_tid(u) = T22
                else
                    bcc_tid(u) = T21
                end if
            else if (ibcc_ver == 2) then
                ! ABCG2 lines 100-105: [SB,DB] non-aromatic imine/oxime/azo/isocyanate N2
                if (n_SB_strict == 1 .and. n_DB_strict == 1) then
                    w1 = nb_atm(1, u); w2 = nb_atm(2, u)
                    if ((eleidx(w1) == 6 .and. nnb(w1) == 2 .and. has_nbr_zd(w1, u, 8, 1)) .or. &
                        (eleidx(w2) == 6 .and. nnb(w2) == 2 .and. has_nbr_zd(w2, u, 8, 1))) then
                        bcc_tid(u) = T2A
                    else if ((eleidx(w1) == 6 .and. nnb(w1) == 2 .and. has_nbr_zd(w1, u, 16, 1)) .or. &
                             (eleidx(w2) == 6 .and. nnb(w2) == 2 .and. has_nbr_zd(w2, u, 16, 1))) then
                        bcc_tid(u) = T2B
                    else if ((eleidx(w1) == 6 .and. nnb(w1) == 2) .or. &
                             (eleidx(w2) == 6 .and. nnb(w2) == 2)) then
                        bcc_tid(u) = T2C
                    else if ((eleidx(w1) == 6 .and. nnb(w1) == 3 .and. eleidx(w2) == 7 .and. nnb(w2) == 2) .or. &
                             (eleidx(w2) == 6 .and. nnb(w2) == 3 .and. eleidx(w1) == 7 .and. nnb(w1) == 2)) then
                        bcc_tid(u) = T2D
                    else if ((eleidx(w1) == 6 .and. nnb(w1) == 3 .and. eleidx(w2) == 8 .and. nnb(w2) == 2) .or. &
                             (eleidx(w2) == 6 .and. nnb(w2) == 3 .and. eleidx(w1) == 8 .and. nnb(w1) == 2)) then
                        bcc_tid(u) = T2E
                    else if ((eleidx(w1) == 6 .and. nnb(w1) == 3) .or. &
                             (eleidx(w2) == 6 .and. nnb(w2) == 3)) then
                        bcc_tid(u) = T29
                    end if
                end if
                ! ABCG2 line 106: 28 = [RG5]
                if (bcc_tid(u) == 0 .and. in_rg5(u)) bcc_tid(u) = T28
                ! ABCG2 lines 107-108: 27 = [RG6] (C3(N2[RG6])), 26 = [RG6] (C3(C3(N2[RG6])))
                if (bcc_tid(u) == 0 .and. in_rg6(u)) then
                    do k = 1, 2
                        c1 = nb_atm(k, u)
                        if (eleidx(c1) /= 6 .or. nnb(c1) /= 3) cycle
                        do k2 = 1, nnb(c1)
                            w = nb_atm(k2, c1)
                            if (w == u) cycle
                            if (eleidx(w) == 7 .and. nnb(w) == 2 .and. in_rg6(w)) then
                                bcc_tid(u) = T27; exit
                            end if
                        end do
                        if (bcc_tid(u) /= 0) exit
                    end do
                    if (bcc_tid(u) == 0) then
                        do k = 1, 2
                            c1 = nb_atm(k, u)
                            if (eleidx(c1) /= 6 .or. nnb(c1) /= 3) cycle
                            do k2 = 1, nnb(c1)
                                c2 = nb_atm(k2, c1)
                                if (c2 == u .or. eleidx(c2) /= 6 .or. nnb(c2) /= 3) cycle
                                do k3 = 1, nnb(c2)
                                    w = nb_atm(k3, c2)
                                    if (w == c1 .or. w == u) cycle
                                    if (eleidx(w) == 7 .and. nnb(w) == 2 .and. in_rg6(w)) then
                                        bcc_tid(u) = T26; exit
                                    end if
                                end do
                                if (bcc_tid(u) /= 0) exit
                            end do
                            if (bcc_tid(u) /= 0) exit
                        end do
                    end if
                end if
                if (bcc_tid(u) == 0) then
                    if (n_sb == 1 .and. n_db == 1) then
                        bcc_tid(u) = T24
                    else
                        bcc_tid(u) = T25
                    end if
                end if
            else
                if (n_sb == 1 .and. n_db == 1) then
                    bcc_tid(u) = T24
                else if (in_rg5(u)) then
                    matched = .false.
                    do r = 1, nring
                        if (ring_len(r) /= 5) cycle
                        if (.not. any(ring_atms(1:5, r) == u)) cycle
                        n_n2_r5 = 0
                        do j = 1, 5
                            w = ring_atms(j, r)
                            if (eleidx(w) == 7 .and. nnb(w) == 2) n_n2_r5 = n_n2_r5 + 1
                        end do
                        if (n_n2_r5 >= 4) then
                            matched = .true.; exit
                        end if
                    end do
                    if (matched) then
                        bcc_tid(u) = T24
                    else
                        bcc_tid(u) = T25
                    end if
                else
                    bcc_tid(u) = T25
                end if
            end if
        else
            bcc_tid(u) = T25
        end if

    ! ---- Sulfur (51..53; ABCG2 adds 50 for episulfide RG3 and 54 for -S-P(=O/S)-) ----
    case (16)
        if (du == 2 .and. ibcc_ver == 2) then
            if (nh_atm(u) == 0 .and. in_rg3(u) .and. &
                eleidx(nb_atm(1, u)) == 6 .and. eleidx(nb_atm(2, u)) == 6) then
                bcc_tid(u) = T50
            else
                matched = .false.
                do k = 1, 2
                    v = nb_atm(k, u)
                    if (eleidx(v) == 15 .and. nnb(v) == 4) then
                        if (has_nbr_zd(v, u, 8, 1) .or. has_nbr_zd(v, u, 16, 1)) then
                            matched = .true.; exit
                        end if
                    end if
                end do
                if (matched) then
                    bcc_tid(u) = T54
                else
                    bcc_tid(u) = T51
                end if
            end if
        else if (du <= 2) then
            bcc_tid(u) = T51
        else if (du == 3) then
            bcc_tid(u) = T52
        else
            bcc_tid(u) = T53
        end if

    ! ---- Non-BCC elements (e.g. B, Al, Zn, Na, Mg, etc.) ----
    case default
        bcc_tid(u) = 0
    end select
end do
deallocate(nh_atm, in_rg, in_rg3, in_rg5, in_rg6, ar12, ar23, has_db_atm)

contains

    logical function is_xx(z_in)
    integer,intent(in) :: z_in
    is_xx = (z_in == 6 .or. z_in == 7 .or. z_in == 8 .or. z_in == 15 .or. z_in == 16)
    end function

    logical function is_xb(z_in, d_in)
    integer,intent(in) :: z_in, d_in
    is_xb = (z_in == 6 .and. d_in == 3) .or. &
            (z_in == 7 .and. (d_in == 2 .or. d_in == 3)) .or. &
            (z_in == 8 .and. d_in == 2) .or. &
            (z_in == 15 .and. d_in == 2) .or. &
            (z_in == 16 .and. d_in == 2)
    end function

    logical function are_bonded(i1, i2)
    integer,intent(in) :: i1, i2
    integer :: kk
    are_bonded = .false.
    do kk = 1, nnb(i1)
        if (nb_atm(kk, i1) == i2) then
            are_bonded = .true.; return
        end if
    end do
    end function

    integer function count_nbr_zd(node, excl, zt, dt)
    integer,intent(in) :: node, excl, zt, dt
    integer :: kk, ww
    count_nbr_zd = 0
    do kk = 1, nnb(node)
        ww = nb_atm(kk, node)
        if (ww == excl) cycle
        if (eleidx(ww) == zt .and. nnb(ww) == dt) count_nbr_zd = count_nbr_zd + 1
    end do
    end function

    logical function has_nbr_zd(node, excl, zt, dt)
    integer,intent(in) :: node, excl, zt, dt
    has_nbr_zd = (count_nbr_zd(node, excl, zt, dt) >= 1)
    end function

    logical function is_c3_xa1(v_in, excl, zxa)
    integer,intent(in) :: v_in, excl, zxa
    is_c3_xa1 = (eleidx(v_in) == 6 .and. nnb(v_in) == 3 .and. has_nbr_zd(v_in, excl, zxa, 1))
    end function

    logical function is_c3_co_ar1(c_co, prev)
    integer,intent(in) :: c_co, prev
    integer :: kk, ww
    logical :: f_o1, f_ar1
    is_c3_co_ar1 = .false.
    if (eleidx(c_co) /= 6 .or. nnb(c_co) /= 3) return
    f_o1 = .false.; f_ar1 = .false.
    do kk = 1, nnb(c_co)
        ww = nb_atm(kk, c_co)
        if (ww == prev) cycle
        if (eleidx(ww) == 8 .and. nnb(ww) == 1) f_o1 = .true.
        if (eleidx(ww) == 6 .and. nnb(ww) == 3 .and. atm_ar1(ww)) f_ar1 = .true.
    end do
    is_c3_co_ar1 = (f_o1 .and. f_ar1)
    end function

end subroutine


!!---- Partition atoms into topological equivalence classes via deterministic
!!     1-WL (Weisfeiler-Lehman) graph color refinement over element, degree,
!!     base BCC atom type, and resonance-canonicalized BCC bond types (so
!!     aromatic 7/8 and symmetric guanidinium/amidinium C(13)-N(23) bonds are
!!     invariant to Kekule choice).
subroutine am1bcc_find_equiv_groups(natm, eleidx, nbond, bcc_atype, bcc_btype, &
                                    maxnb, nnb, nb_atm, nb_bnd, equiv_grp)
implicit none
integer,intent(in) :: natm, eleidx(natm), nbond, bcc_atype(natm), bcc_btype(max(1, nbond))
integer,intent(in) :: maxnb, nnb(natm), nb_atm(maxnb, natm), nb_bnd(maxnb, natm)
integer,intent(out) :: equiv_grp(natm)

integer :: i, k, k2, iter, v, bt, ec, ncls, ncls_old, tmp_k, deg_i
integer,allocatable :: col(:), new_col(:), sig_len(:), ord(:), sig(:,:)
integer :: nbr_key(maxnb)
logical :: same

if (natm <= 0) return
if (natm == 1) then
    equiv_grp(1) = 1
    return
end if

allocate(col(natm), new_col(natm), sig_len(natm), ord(natm), sig(2 + maxnb, natm))

! Initial color signature from (eleidx, degree, bcc_atype)
do i = 1, natm
    sig(1, i) = eleidx(i) * 10000 + nnb(i) * 100 + bcc_atype(i)
    sig_len(i) = 1
end do
call assign_dense_colors(natm, col, ncls)

! Iterative 1-WL neighborhood refinement until class count stabilizes
do iter = 1, natm
    ncls_old = ncls
    do i = 1, natm
        deg_i = nnb(i)
        sig(1, i) = col(i)
        sig(2, i) = deg_i
        do k = 1, deg_i
            v = nb_atm(k, i)
            bt = bcc_btype(nb_bnd(k, i))
            ! Canonicalize Kekule-dependent aromatic (7/8) and guanidinium/amidinium C(13)-N(23) edges
            if (bt == 7 .or. bt == 8) then
                ec = 7
            else if ((bt == 1 .or. bt == 2) .and. &
                     ((bcc_atype(i) == 13 .and. bcc_atype(v) == 23) .or. &
                      (bcc_atype(i) == 23 .and. bcc_atype(v) == 13))) then
                ec = 12
            else
                ec = bt
            end if
            nbr_key(k) = ec * 100000 + col(v)
        end do
        ! Insertion sort neighbor keys for canonical multiset ordering
        do k = 2, deg_i
            tmp_k = nbr_key(k)
            k2 = k - 1
            do while (k2 >= 1)
                if (nbr_key(k2) <= tmp_k) exit
                nbr_key(k2 + 1) = nbr_key(k2)
                k2 = k2 - 1
            end do
            nbr_key(k2 + 1) = tmp_k
        end do
        do k = 1, deg_i
            sig(2 + k, i) = nbr_key(k)
        end do
        sig_len(i) = 2 + deg_i
    end do
    call assign_dense_colors(natm, new_col, ncls)
    col = new_col
    if (ncls == ncls_old .or. ncls == natm) exit
end do

equiv_grp(:) = col(:)
deallocate(col, new_col, sig_len, ord, sig)

contains

    subroutine assign_dense_colors(n, c_out, n_out)
    integer,intent(in) :: n
    integer,intent(out) :: c_out(n), n_out
    integer :: ii, idx_cur, idx_prev, root, child, heap_end, tmp_ord

    do ii = 1, n
        ord(ii) = ii
    end do
    ! O(N log N) iterative heapsort of atom indices lexicographically by signature
    do ii = n / 2, 1, -1
        root = ii
        do while (2 * root <= n)
            child = 2 * root
            if (child + 1 <= n) then
                if (cmp_sig(ord(child), ord(child + 1)) < 0) child = child + 1
            end if
            if (cmp_sig(ord(root), ord(child)) < 0) then
                tmp_ord = ord(root); ord(root) = ord(child); ord(child) = tmp_ord
                root = child
            else
                exit
            end if
        end do
    end do
    do heap_end = n, 2, -1
        tmp_ord = ord(1); ord(1) = ord(heap_end); ord(heap_end) = tmp_ord
        root = 1
        do while (2 * root <= heap_end - 1)
            child = 2 * root
            if (child + 1 <= heap_end - 1) then
                if (cmp_sig(ord(child), ord(child + 1)) < 0) child = child + 1
            end if
            if (cmp_sig(ord(root), ord(child)) < 0) then
                tmp_ord = ord(root); ord(root) = ord(child); ord(child) = tmp_ord
                root = child
            else
                exit
            end if
        end do
    end do

    n_out = 1
    c_out(ord(1)) = 1
    do ii = 2, n
        idx_prev = ord(ii - 1)
        idx_cur = ord(ii)
        same = (cmp_sig(idx_prev, idx_cur) == 0)
        if (.not. same) n_out = n_out + 1
        c_out(idx_cur) = n_out
    end do
    end subroutine

    integer function cmp_sig(i1, i2)
    integer,intent(in) :: i1, i2
    integer :: kk, lmin
    cmp_sig = 0
    lmin = min(sig_len(i1), sig_len(i2))
    do kk = 1, lmin
        if (sig(kk, i1) < sig(kk, i2)) then
            cmp_sig = -1; return
        else if (sig(kk, i1) > sig(kk, i2)) then
            cmp_sig = 1; return
        end if
    end do
    if (sig_len(i1) < sig_len(i2)) then
        cmp_sig = -1
    else if (sig_len(i1) > sig_len(i2)) then
        cmp_sig = 1
    end if
    end function

end subroutine
