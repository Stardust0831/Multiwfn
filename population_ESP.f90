!!!-------- Summary of routines for electrostatic potential (ESP) fitting atomic charges
!RESP !Calculate RESP charges, including interface and helper routines (RESPiter, showeqvcons, genPGeqvcons)
!fitESP !Calculate MK, CHELPG, HLY and TrEsp charges, including interface and helper routines (setMKpt, setCHELPGpt, setHLYgrid, setHLYpt, build_ESP_linmat, pointcloseatom, setESPfitvdwr, loadgauESP_num, loadgauESP, fitESP_calcESP, unitspherept, outallchg)
!REPEAT !Calculate REPEAT charges for periodic systems, including interface and helper routines


!!============================ ESP charge ============================!!
!!============================ ESP charge ============================!!
!!============================ ESP charge ============================!!
!!============================ ESP charge ============================!!
!!============================ ESP charge ============================!!


!!------------ Calculate Restrained ElectroStatic Potential (RESP) charge
subroutine RESP
use util
use defvar
use functions
implicit real*8 (a-h,o-z)
character molfilepath*200,gauoutfilepath*200,eqvconsfilepath*200,addcenfilepath*200,c200tmp*200,c2000tmp*2000
real*8 :: hyper_a=0.0005D0,hyper_a_1=0.0005D0,hyper_a_2=0.001D0,hyper_b=0.1D0 !Hyperbolic restraint parameters
integer :: ideterbond=1,igridtype=1,iradiisel=1,iESPtype=1
real*8 tmpmat(1,1)
integer :: maxRESPiter=300
real*8 :: RESPconv=0.000001D0
!Charge constraint
character chgconsfilepath*200
integer nchgcons !The number of charge constraint terms
integer,allocatable :: chgconsnatm(:) !The i index is number of atoms in charge constraint i
integer,allocatable :: chgconsatm(:,:) !chgconsatm(1:chgconsnatm(i),i) is the atom indices of charge constraint i
real*8,allocatable :: chgconsval(:) !Value of charge constraint
!Conformation information
integer nconf
character(len=200),allocatable :: conffilepath(:) !File path of each conformation
real*8,allocatable :: confweight(:)
real*8,allocatable :: fitcen(:,:,:) !x/y/z, atom index, conformer index
!About distribution of fitting points
integer :: nMKlayer=4
real*8 :: espfitvdwr(nelesupp),sclvdwlayer(100)=(/1.4D0,1.6D0,1.8D0,2D0,(0D0,i=5,100)/)
real*8 :: fitspc=0.566917796573677D0 !0.3/b2a, spacing between grid for CHELPG
real*8 :: extdis=5.29123276802099D0 !2.8/b2a, extend 2.8 Angstrom to each side for CHELPG
real*8 :: MKptdens=1.68017136515525D0 !6D0*b2a**2, 6.0 points per Angstrom^2 of MK type. Multiply by b2a**2 to convert to Bohr**2
!HLY grid and weighting parameters (default: (75,302) Becke grid, built-in H-Lr densities)
integer :: nHLYrad=75,nHLYsph=302,iHLYatmdens=1
real*8 :: HLYsigma=0.8D0,HLYlnrhoref=-9D0,HLYwcut=1D-6
integer :: HLYatmlist(ncenter)
integer :: iusewei,nweipt
!Arrays used in ESP fitting
integer :: maxESPpt !The maximum of number of fitting points among all conformers (used to allocate ESPpt and ESPptval)
integer,allocatable :: nESPpt(:) !The actual number of fitting points of each conformer
real*8,allocatable :: ESPptval(:,:) !ESP values, conformer index
real*8,allocatable :: ESPpt(:,:,:) !x/y/z, fitting point index, conformer index
real*8,allocatable :: ESPptwei(:,:) !Quadrature weights for HLY fitting points (1,nconf dummy when MK/CHELPG)
real*8,allocatable :: pts_hly(:,:),wei_hly(:) !Temporary single-conformer HLY buffers
real*8,allocatable :: ESPpt_tmp(:,:,:),ESPptval_tmp(:,:),ESPptwei_tmp(:,:) !Used only if resizing multi-conformer arrays
real*8,allocatable :: fitcenvdwr(:) !vdW radius of each fitting center
integer :: MKatmlist(ncenter) !Record index of atoms used to construct MK fitting points
integer :: CHELPGatmlist(ncenter) !Record index of atoms used to construct CHELPG fitting points
real*8,allocatable :: atmchg(:) !Final result
real*8,allocatable :: atmchg_stage1(:) !Record stage 1 result of standard RESP
!eqvlist records equivalence relationship. neqvlist is the number of equivalence constraints, eqvlistlen is the number of atoms in each equivalence constraint
!If e.g. eqvlist(1:eqvlistlen(3),3) contains 5,6, that means atoms 5 and 6 should be contrainted to be equivalent.
!If eqvlistlen(i) is 1, that means no equivalence constraint is imposed to atom i
integer neqvlist
integer,allocatable :: eqvlistlen(:),eqvlist(:,:)
!Arrays used for constructing standard RESP type of constraint 
real*8 bondedmat(ncenter,ncenter) !1/0 means the two atoms are bonded / not bonded
integer H_list(5) !Temporarily record index
integer nCHlist,CHlist(ncenter) !Record index of sp3 carbons, methyl carbons, and hydrogens attached to them, they are atoms to be fitted in RESP stage 2. nCHlist is actual length
integer neqvlist_H,eqvlistlen_H(ncenter),eqvlist_H(10,ncenter) !Constraint hydrogens in -CH3, =CH2, -CH2- to be equivalent

interface
    subroutine setHLYpt(nfitcen,fitcen,nHLYrad,nHLYsph,HLYsigma,HLYlnrhoref,HLYwcut,iHLYatmdens,&
        nHLYatoms,HLYatmlist,nESPpt,ESPpt,ESPptwei)
        integer,intent(in) :: nfitcen,nHLYrad,nHLYsph,iHLYatmdens,nHLYatoms,HLYatmlist(nHLYatoms)
        real*8,intent(in) :: fitcen(3,nfitcen),HLYsigma,HLYlnrhoref,HLYwcut
        integer,intent(out) :: nESPpt
        real*8,allocatable,intent(out) :: ESPpt(:,:),ESPptwei(:)
    end subroutine
end interface

if (.not.allocated(b).and.ifiletype/=4) then
    write(*,"(a)") " Error: Your input file does not contain wavefunction information at all, &
	&evidently the RESP charges cannot be calculated! You should use &
	&e.g. .wfn/wfx/mwfn/fch/molden... as input file, see Section 2.5 of Multiwfn manual"
    write(*,*) "Press ENTER button to return"
    read(*,*)
    return
end if

!By default, only one conformer
nconf=1
allocate(confweight(nconf),conffilepath(nconf))
confweight(1)=1
conffilepath(1)=firstfilename

ifloadconflist=0
iloadgau=0
ieqvcons=2
ichgcons=0 !=0/1 apply/disable charge constraint
naddcen=0 !The number of additional fitting centers

maincyc: do while(.true.) !Main loop

do while(.true.) !Interface loop
	write(*,*)
	write(*,*) "            ------------ Calculation of RESP charges ------------"
	if (ifloadconflist==0) write(*,*) "-1 Load list of conformer and weights from external file"
	if (ifloadconflist==1) write(*,"(a,i4,a)") "-1 Reload list of conformers from external file, current:",nconf," conformers"
	write(*,*) "0 Return"
	write(*,*) "1 Start standard two-stage RESP fitting calculation"
	write(*,*) "2 Start one-stage ESP fitting calculation with constraints"
	if (iloadgau==0) then
		if (igridtype==1) write(*,*) "3 Set method and parameters for distributing fitting points, current: MK"
		if (igridtype==2) write(*,*) "3 Set method and parameters for distributing fitting points, current: CHELPG"
		if (igridtype==3) write(*,*) "3 Set method and parameters for distributing fitting points, current: HLY"
	end if
	write(*,*) "4 Set hyperbolic penalty and various other running parameters"
	if (ieqvcons==0) write(*,*) "5 Set equivalence constraint in fitting, current: No constraint"
	if (ieqvcons==1) write(*,*) "5 Set equivalence constraint in fitting, current: Customized"
	if (ieqvcons==2) write(*,*) "5 Set equivalence constraint in fitting, current: H in CH2 and CH3"
	if (ichgcons==0) write(*,*) "6 Set charge constraint in fitting, current: No constraint"
	if (ichgcons==1) write(*,*) "6 Set charge constraint in fitting, current: Customized"
	if (ideterbond==1) write(*,*) "7 Set the way of determining connectivity, current: Guess from bond length"
	if (ideterbond==2) write(*,*) "7 Set the way of determining connectivity, current: Load from .mol"
	if (iloadgau==0) write(*,"(a)") " 8 Toggle if loading fitting points and ESP values &
    &from Gaussian output file of pop=MK/CHELPG task with IOp(6/33=2) during the calculation, current: No"
	if (iloadgau==1) write(*,"(a)") " 8 Toggle if loading fitting points and ESP values &
    &from Gaussian output file of pop=MK/CHELPG task with IOp(6/33=2) during the calculation, current: Yes"
    if (naddcen==0) then
        write(*,*) "9 Load additional fitting centers, current: None"
    else
        write(*,"(a,i6,a)") " 9 Load additional fitting centers, current:",naddcen," additional centers"
    end if
	if (igridtype/=3) then
		if (iradiisel==1) write(*,*) "10 Choose the atomic radii used in fitting, current: Automatic"
		if (iradiisel==2) write(*,*) "10 Choose the atomic radii used in fitting, current: Scaled UFF"
		if (iradiisel==3) write(*,*) "10 Choose the atomic radii used in fitting, current: Customized"
	end if
	if (iESPtype==1) write(*,*) "11 Choose ESP type, current: Nuclear + Electronic"
	if (iESPtype==2) write(*,*) "11 Choose ESP type, current: Electronic"
	if (iESPtype==3) write(*,*) "11 Choose ESP type, current: Transition electronic"
	read(*,*) isel
	
	if (isel==-1) then
		write(*,*) "Input path of the file containing conformer list, e.g. C:\conflist.txt"
		do while(.true.)
			read(*,"(a)") c2000tmp
			inquire(file=c2000tmp,exist=alive)
			if (alive) exit
			write(*,*) "Error: Cannot find the file, input again"
		end do
		open(10,file=c2000tmp,status="old")
		nconf=totlinenum(10,1)
		write(*,"(' There are',i5,' conformers')") nconf
		deallocate(conffilepath,confweight)
		allocate(conffilepath(nconf),confweight(nconf))
		rewind(10)
		do iconf=1,nconf
			read(10,"(a)") c200tmp
			isep=index(trim(c200tmp),' ',back=.true.)
			read(c200tmp(:isep-1),"(a)") conffilepath(iconf)
			read(c200tmp(isep+1:),*) confweight(iconf)
			inquire(file=conffilepath(iconf),exist=alive)
			if (.not.alive) then
				write(*,"(/,a)") " Error: Cannot find "//trim(conffilepath(iconf))
				write(*,*) "Press ENTER button to cancel the loading"
				read(*,*)
				nconf=1
				close(10)
				cycle maincyc
			end if
		end do
		close(10)
		totwei=sum(confweight)
		write(*,"(' Sum of weights:',f12.6)") totwei
		if (abs(totwei-1)>0.001D0) write(*,*) "Warning: The sum of weights deviates from 1.0 evidently!"
		ifloadconflist=1
	else if (isel==0) then
		Return
	else if (isel==1.or.isel==2) then !Start calculation
		exit
	else if (isel==3) then
		write(*,*) "Use which kind of fitting points?"
		write(*,*) "1 MK grid"
		write(*,*) "2 CHELPG grid"
		write(*,*) "3 Hu-Lu-Yang (HLY) grid"
		read(*,*) igridtype
		if (igridtype==1) then
			do while(.true.)
				write(*,*)
				write(*,*) "0 Return"
				write(*,"(' 1 Set number of points per Angstrom^2, current:',f10.3)") MKptdens/b2a**2 !Temporary convert to Angstrom**2 for convention
				write(*,"(' 2 Set number of layers per atom, current:',i4)") nMKlayer
				write(*,"(' 3 Set the value times van der Waals radius in each layer')")
				read(*,*) isel2
				if (isel2==0) then
					exit
				else if (isel2==1) then
					write(*,*) "Input a number (in per Angstrom^2), e.g. 6.0"
					read(*,*) MKptdens
					MKptdens=MKptdens*b2a**2
				else if (isel2==2) then
					write(*,*) "Input a value, e.g. 5"
					read(*,*) nMKlayer
				else if (isel2==3) then
					write(*,*) "Current values:"
					do ilayer=1,nMKlayer
						write(*,"(' Layer',i3,':',f8.4)") ilayer,sclvdwlayer(ilayer)
					end do
					write(*,*)
					do ilayer=1,nMKlayer
						write(*,"(a,i3,', e.g. 1.5')") " Input value for layer",ilayer
						read(*,*) sclvdwlayer(ilayer)
					end do
				end if
			end do
		else if (igridtype==2) then
			do while(.true.)
				write(*,*)
				write(*,*) "0 Return"
				write(*,"(' 1 Set grid spacing, current:',f7.3,' Bohr (',f7.3,' Angstrom)')") fitspc,fitspc*b2a
				write(*,"(' 2 Set box extension, current:',f7.3,' Bohr (',f7.3,' Angstrom)')") extdis,extdis*b2a
				read(*,*) isel2
				if (isel2==0) then
					exit
				else if (isel2==1) then
					write(*,*) "Input a value in Bohr, e.g. 0.5"
					read(*,*) fitspc
				else if (isel2==2) then
					write(*,*) "Input a value in Bohr, e.g. 6.5"
					read(*,*) extdis
				end if
			end do
		else if (igridtype==3) then
			do while(.true.)
				write(*,*)
				write(*,*) "0 Done"
				write(*,"(' 1 Set number of integration points, current: (',i0,',',i0,')')") nHLYrad,nHLYsph
				if (iHLYatmdens==1) then
					write(*,"(a)") " 2 Choose atomic density source, current: Multiwfn built-in (H-Lr)"
				else
					write(*,"(a)") " 2 Choose atomic density source, current: HLY paper Table 1 (H,C,N,O,P,S)"
				end if
				read(*,*) isel2
				if (isel2==0) then
					exit
				else if (isel2==1) then
					call setHLYgrid(nHLYrad,nHLYsph)
				else if (isel2==2) then
					write(*,*) "Choose atomic electron density source for HLY weighting function W(r):"
					write(*,"(a)") " 1 Multiwfn built-in spherically averaged atomic densities (H-Lr, recommended, analogous to Gaussian HLYGAt)"
					write(*,"(a)") " 2 Multi-exponential fits in Table 1 of HLY 2007 paper (H, C, N, O, P, S; falls back to built-in for other elements)"
					read(*,*) itmp
					if (itmp==1.or.itmp==2) iHLYatmdens=itmp
				end if
			end do
		end if
		
	else if (isel==4) then
		do while(.true.)
			write(*,*)
			write(*,*) "0 Return"
			write(*,"(' 1 Set tightness parameter (b), current:',f8.5)") hyper_b
			write(*,"(' 2 Set restraint strength (a) for one-stage fitting, current:',f8.5)") hyper_a
			write(*,"(' 3 Set restraint strength in stage 1 of standard RESP, current:',f8.5)") hyper_a_1
			write(*,"(' 4 Set restraint strength in stage 2 of standard RESP, current:',f8.5)") hyper_a_2
			write(*,"(' 5 Set maximum number of RESP iterations, current:',i4)") maxRESPiter
			write(*,"(' 6 Set convergence threshold of RESP charge, current:',f14.10)") RESPconv
			read(*,*) isel2
			if (isel2==0) then
				exit
			else if (isel2==1) then
				write(*,*) "Input a value, e.g. 0.1"
				read(*,*) hyper_b
			else if (isel2==2) then
				write(*,*) "Input a value, e.g. 0.0005"
				read(*,*) hyper_a
			else if (isel2==3) then
				write(*,*) "Input a value, e.g. 0.0005"
				read(*,*) hyper_a_1
			else if (isel2==4) then
				write(*,*) "Input a value, e.g. 0.002"
				read(*,*) hyper_a_2
			else if (isel2==5) then
				write(*,*) "Input maximum number of RESP iterations, e.g. 35"
				read(*,*) maxRESPiter
			else if (isel2==6) then
				write(*,*) "Input charge convergence threshold, e.g. 0.0001"
				read(*,*) RESPconv
			end if
			write(*,*) "Done!"
		end do
		
	else if (isel==5) then
        write(*,*)
        write(*,"(a)") " Please select options 1~3. You can also use options 10 or 11 to generate file containing &
        &equivalence constraint, which can then be utilized by option 1"
        write(*,"(a)") " Note: For standard two-stage RESP fitting, options 0 and 1 only take effect for the first stage"
        do while(.true.)
            write(*,*)
		    write(*,*) "0 No equivalence constraint will be imposed"
		    write(*,*) "1 Load equivalence constraint setting from external plain text file"
		    write(*,"(a)") " 2 Constraint H in each =CH2, -CH2-, CH3 to be equivalent in one-stage fitting"
            write(*,"(a)") " 10 Export equivalence constraint corresponding to ""H in each =CH2, -CH2-, CH3"" to eqvcons_H.txt in current folder"
            write(*,"(a)") " 11 Generate equivalence constraint according to point group of global or local geometry and write to eqvcons_PG.txt in current folder" 
            read(*,*) ieqvcons
            if (ieqvcons==0) then
                write(*,*) "OK, no equivalence constraint will be imposed"
		    else if (ieqvcons==1) then
			    write(*,*) "Input path of the plain text file, e.g. C:\eqvcons.txt"
                write(*,*) "If pressing ENTER button directly, eqvcons.txt in current folder will be loaded"
			    do while(.true.)
				    read(*,"(a)") eqvconsfilepath
                    if (eqvconsfilepath==" ") eqvconsfilepath="eqvcons.txt"
				    inquire(file=eqvconsfilepath,exist=alive)
				    if (alive) exit
				    write(*,*) "Error: Cannot find the file, input again"
			    end do
			    write(*,*) "OK, equivalence constraint will be loaded from it during calculation"
            else if (ieqvcons==2) then
                write(*,*) "OK, this equivalence constraint will be employed during calculation"
            else if (ieqvcons==10) then
                ieqvold=ieqvcons
                ieqvcons=3
                goto 20
30              write(*,"(a)") " Done! The equivalence constraint has been exported to eqvcons_H.txt in current folder"
                ieqvcons=ieqvold
            else if (ieqvcons==11) then
                if (naddcen>0) write(*,"(a)") " Note: This function cannot be used to detect point group for additional fitting centers"
                call genPGeqvcons
		    end if
            if (ieqvcons==0.or.ieqvcons==1.or.ieqvcons==2) exit
        end do
		
	else if (isel==6) then
        write(*,"(a)") " NOTE: For standard two-stage RESP fitting, below options only take effect for the first stage!!!"
        write(*,*)
		write(*,*) "0 No charge constraint will be imposed" 
		write(*,*) "1 Load charge constraint setting from external plain text file"
		read(*,*) ichgcons
		if (ichgcons==1) then
			write(*,*) "Input path of the plain text file, e.g. C:\chgcons.txt"
			do while(.true.)
				read(*,"(a)") chgconsfilepath
				inquire(file=chgconsfilepath,exist=alive)
				if (alive) exit
				write(*,*) "Cannot find the file, input again"
			end do
			write(*,*) "OK, charge constraints will be loaded from it during calculation"
		end if
		
	else if (isel==7) then
		write(*,*) "1 Guess connectivity based on atomic covalent radii and interatomic distance"
		write(*,*) "2 Load connectivity from a .mol or .mol2 file"
		read(*,*) ideterbond
		if (ideterbond==2) then
			write(*,*) "Input file path of the .mol or .mol2 file, e.g. C:\tsushima_yoshiko.mol"
			do while(.true.)
				read(*,"(a)") molfilepath
				inquire(file=molfilepath,exist=alive)
				if (alive) exit
				write(*,*) "Cannot find the file, input again"
			end do
			write(*,*) "OK, the connectivity will be loaded from this file during calculation"
		end if
		
	else if (isel==8) then
		if (iloadgau==1) then
			iloadgau=0
		else if (iloadgau==0) then
			iloadgau=1
			write(*,"(a)") " OK, ESP fitting points with ESP values will be directly loaded from specified Gaussian output file during the calculation"
		end if
        
    else if (isel==9) then
        write(*,*) "Input path of the file containing additional fitting centers, e.g. C:\tmp.txt"
        if (naddcen>0) write(*,*) "If you press ENTER button directly, the already loaded ones will be cleaned"
        read(*,"(a)") addcenfilepath
        if (addcenfilepath==" ") then
            naddcen=0
            write(*,*) "The current additional fitting centers have been cleaned"
        else
            inquire(file=addcenfilepath,exist=alive)
            if (.not.alive) then
                write(*,*) "Error: Cannot find the file! Press ENTER button to cancel"
                read(*,*)
                cycle
            end if
	        open(10,file=addcenfilepath,status="old")
            read(10,*) naddcen
            close(10)
            write(*,"(i6,' additional centers will be loaded from this file before fitting')") naddcen
        end if
		
	else if (isel==10) then
		write(*,*) "Please choose the way of determining atomic radii:"
		write(*,"(a)") " 1 Automatic (The radii actually used will depend on the way of distributing fitting points)"
		write(*,"(a)") " 2 UFF radii scaled by 1/1.2, defined for entire periodic table"
		write(*,"(a)") " 3 Customized (The radii will be loaded from external file during fitting)"
		read(*,*) iradiisel
		
	else if (isel==11) then
		write(*,*) "Choose ESP type:"
		write(*,*) "1 Nuclear + Electronic"
		write(*,*) "2 Electronic only"
		write(*,*) "3 Transition electronic (Mainly used for deriving TrEsp charges)"
		read(*,*) iESPtype
		if (iESPtype==3) then
			hyper_a=0
			write(*,*) "Note: Restraint strength (a) for one-stage fitting has been set to zero"
			if (ieqvcons/=0) then
				ieqvcons=0
				write(*,*) "Note: Atom equivalence constraint has been removed"
			end if
		end if
	end if
end do !end interface cycle


!*** Prepare calculation ***
nfitcen=ncenter+naddcen !Actual number of fitting centers
allocate(fitcen(3,nfitcen,nconf),fitcenvdwr(nfitcen),nESPpt(nconf))
allocate(atmchg(nfitcen),atmchg_stage1(nfitcen),eqvlistlen(nfitcen))
allocate(eqvlist(500,nfitcen)) !The size is sufficiently large

!Generate fitting centers, fitting points and calculate ESP value using internal code
if (iloadgau==0) then
	!Set and check sanity of vdW radii used in fitting (not needed for HLY)
	if (igridtype/=3) then
		espfitvdwr=-1
		if (iradiisel==1) then !Radii defined in MK or CHELPG 
			call setESPfitvdwr(igridtype,espfitvdwr)
		else if (iradiisel==2) then !Scaled UFF radii
			call setESPfitvdwr(0,espfitvdwr)
		else if (iradiisel==3) then !Customized radii
			call setESPfitvdwr(-1,espfitvdwr)
		end if
	    !Set vdW radius for each fitting center
		do iatm=1,ncenter
			fitcenvdwr(iatm)=espfitvdwr(a(iatm)%index)
		end do
	    if (naddcen>0) then
	        fitcenvdwr(ncenter+1:nfitcen)=0
	        write(*,*) "Note: Radii of all additional fitting centers are set to zero"
	    end if
	else
		fitcenvdwr=0D0
	end if
	
	!Cycle conformers. nconf may be 1
	do iconf=1,nconf
		if (ifloadconflist==1) then
			write(*,"(a,i5)") " Generating fitting points and calculate ESP for conformer",iconf
			call dealloall(1)
			call readinfile(conffilepath(iconf),1)
		end if
		!Generate information of fitting centers
		do iatm=1,ncenter !Real atoms
			fitcen(1,iatm,iconf)=a(iatm)%x
			fitcen(2,iatm,iconf)=a(iatm)%y
			fitcen(3,iatm,iconf)=a(iatm)%z
		end do
        if (naddcen>0) then !Additional fitting centers
            write(*,*) "Loading additional fitting centers"
            open(10,file=addcenfilepath,status="old")
            read(10,*)
            if (iconf>1) then
                nskip=(naddcen+1)*(iconf-1)
                do iskip=1,nskip
                    read(10,*)
                end do
            end if
            write(*,*) "Coordinate of loaded additional fitting centers (Angstrom):"
            do iaddcen=1,naddcen
                read(10,*) xtmp,ytmp,ztmp
                write(*,"(i6,3f12.6)") iaddcen,xtmp,ytmp,ztmp
                fitcen(1,ncenter+iaddcen,iconf)=xtmp/b2a
                fitcen(2,ncenter+iaddcen,iconf)=ytmp/b2a
                fitcen(3,ncenter+iaddcen,iconf)=ztmp/b2a
            end do
            close(10)
        end if
		
		if (igridtype==1) then !MK
			nMKatoms=ncenter !All atoms are used to construct MK fitting points
			forall(i=1:ncenter) MKatmlist(i)=i
			call setMKpt(1,nfitcen,fitcen(:,:,iconf),fitcenvdwr,nptthis,tmpmat,sclvdwlayer,MKptdens,nMKlayer,nMKatoms,MKatmlist) !The returned number of points is upper limit
			if (iconf==1) then !At the first conformer, allocate large enough size for ESPptval and ESPpt
				maxESPpt=nptthis*2
				allocate(ESPptval(maxESPpt,nconf),ESPpt(3,maxESPpt,nconf),ESPptwei(1,nconf))
				ESPptwei=1D0
			end if
			call setMKpt(2,nfitcen,fitcen(:,:,iconf),fitcenvdwr,nptthis,ESPpt(:,:,iconf),sclvdwlayer,MKptdens,nMKlayer,nMKatoms,MKatmlist)
		else if (igridtype==2) then !CHELPG
			nCHELPGatoms=ncenter !All atoms are used to construct CHELPG fitting points
			forall(i=1:ncenter) CHELPGatmlist(i)=i
			call setCHELPGpt(1,nfitcen,fitcen(:,:,iconf),fitcenvdwr,nptthis,tmpmat,extdis,fitspc,nCHELPGatoms,CHELPGatmlist) !Return actual number of points
			if (iconf==1) then !At the first conformer, allocate large enough size for ESPptval and ESPpt
				maxESPpt=nptthis*2
				allocate(ESPptval(maxESPpt,nconf),ESPpt(3,maxESPpt,nconf),ESPptwei(1,nconf))
				ESPptwei=1D0
			end if
			call setCHELPGpt(2,nfitcen,fitcen(:,:,iconf),fitcenvdwr,nptthis,ESPpt(:,:,iconf),extdis,fitspc,nCHELPGatoms,CHELPGatmlist)
		else if (igridtype==3) then !HLY
			forall(i=1:ncenter) HLYatmlist(i)=i
			call setHLYpt(nfitcen,fitcen(:,:,iconf),nHLYrad,nHLYsph,HLYsigma,HLYlnrhoref,HLYwcut,iHLYatmdens,&
				ncenter,HLYatmlist,nptthis,pts_hly,wei_hly)
			if (nptthis<=0) then
				write(*,*) "Error: No HLY fitting points survived screening! Try reducing weight cutoff."
				deallocate(pts_hly,wei_hly,fitcen,fitcenvdwr,nESPpt,atmchg,atmchg_stage1,eqvlistlen,eqvlist)
				if (allocated(ESPpt)) deallocate(ESPpt,ESPptval,ESPptwei)
				cycle maincyc
			end if
			if (iconf==1) then
				if (nconf==1) then
					maxESPpt=nptthis
				else
					maxESPpt=nptthis*2
				end if
				allocate(ESPptval(maxESPpt,nconf),ESPpt(3,maxESPpt,nconf),ESPptwei(maxESPpt,nconf))
			else if (nptthis>maxESPpt) then
				allocate(ESPpt_tmp(3,nptthis,nconf),ESPptval_tmp(nptthis,nconf),ESPptwei_tmp(nptthis,nconf))
				ESPpt_tmp(:,1:maxESPpt,1:iconf-1)=ESPpt(:,1:maxESPpt,1:iconf-1)
				ESPptval_tmp(1:maxESPpt,1:iconf-1)=ESPptval(1:maxESPpt,1:iconf-1)
				ESPptwei_tmp(1:maxESPpt,1:iconf-1)=ESPptwei(1:maxESPpt,1:iconf-1)
				call move_alloc(ESPpt_tmp,ESPpt)
				call move_alloc(ESPptval_tmp,ESPptval)
				call move_alloc(ESPptwei_tmp,ESPptwei)
				maxESPpt=nptthis
			end if
			ESPpt(:,1:nptthis,iconf)=pts_hly(:,1:nptthis)
			ESPptwei(1:nptthis,iconf)=wei_hly(1:nptthis)
			deallocate(pts_hly,wei_hly)
		end if
		nESPpt(iconf)=nptthis

		!Calculate ESP value at fitting points
		if (nconf==1) then !Show prompts
			call fitESP_calcESP(1,iESPtype,nptthis,ESPpt(:,1:nptthis,iconf),ESPptval(1:nptthis,iconf),conffilepath(iconf))
		else !Don't show prompts
			call fitESP_calcESP(0,iESPtype,nptthis,ESPpt(:,1:nptthis,iconf),ESPptval(1:nptthis,iconf),conffilepath(iconf))
		end if
		
	end do
	
	if (ifloadconflist==1) then
		write(*,*) "Reloading the first file when Multiwfn boots up..."
		call dealloall(1)
		call readinfile(firstfilename,1)
	end if
	
!Reading ESP and coordinates of fitting points from Gaussian Iop(6/33=2) output. File containing geometry must be loaded to provide atom coordinates
else
	if (nconf==1) then
		write(*,"(a)") " Input path of the output file of Gaussian pop=MK/CHELPG task with IOp(6/33=2), e.g. C:\tsushima_yoshiko.out. &
		&Note that the geometry used in the Gaussian calculation must be exactly identical to current geometry"
		do while(.true.)
			read(*,"(a)") gauoutfilepath
			inquire(file=gauoutfilepath,exist=alive)
			if (alive) exit
			write(*,*) "Error: Cannot find the file, input again"
		end do
		write(*,"(a)") " Loading ESP data from "//trim(gauoutfilepath)
		iconf=1
		call loadgauESP_num(gauoutfilepath,nfitcen,nptthis) !Get number of points
		nESPpt(iconf)=nptthis
		maxESPpt=nptthis
		allocate(ESPptval(nptthis,iconf),ESPpt(3,nptthis,iconf),ESPptwei(1,iconf))
		ESPptwei=1D0
		call loadgauESP(gauoutfilepath,nfitcen,fitcen(:,:,iconf),nptthis,ESPpt(:,:,iconf),ESPptval(:,iconf))
	else
		do iconf=1,nconf
			write(*,"(a)") " Loading ESP data from "//trim(conffilepath(iconf))
			call loadgauESP_num(conffilepath(iconf),nfitcen,nptthis) !Get number of points
			if (iconf==1) then !At the first conformer, allocate large enough size for ESPptval and ESPpt
				maxESPpt=nptthis*2
				allocate(ESPptval(maxESPpt,nconf),ESPpt(3,maxESPpt,nconf),ESPptwei(1,nconf))
				ESPptwei=1D0
			end if
			nESPpt(iconf)=nptthis
			call loadgauESP(conffilepath(iconf),nfitcen,fitcen(:,:,iconf),nptthis,ESPpt(:,1:nptthis,iconf),ESPptval(1:nptthis,iconf))
		end do
	end if
end if
write(*,*)


!For standard two-stage RESP fitting, or one-stage fitting with eqv. cons. on H in -CH3, -CH2-, =CH2, &
!we need to identify bonding and generate relevant arrays
if (isel==1.or.ieqvcons==2) then
	!Generate bonding matrix, used to identify -CH3, -CH2-, =CH2 groups
20	bondedmat=0
	if (ideterbond==1) then !Guess bonding relationship
		do i=1,ncenter
			do j=i+1,ncenter
				if ( atomdist(i,j,1)<( covr(a(i)%index)+covr(a(j)%index) )*bondcrit ) bondedmat(i,j)=1
				bondedmat(j,i)=bondedmat(i,j)
			end do
		end do
	else if (ideterbond==2) then !Generate bonding matrix based on loaded connectivity matrix in specified .mol or .mol2 file
		call readmolconn(molfilepath)
		do i=1,ncenter
			do j=i+1,ncenter
				if (connmat(i,j)>0) bondedmat(i,j)=1
				bondedmat(j,i)=bondedmat(i,j)
			end do
		end do
	end if
	
	!Identify active C and H in stage 2 of standard RESP fitting, meantime generate equivalence &
    !list considering hydrogens in each -CH3, -CH2-, =CH2 is equivalent
	neqvlist_H=0
	eqvlist_H=0
	nCHlist=0
	do iatm=1,ncenter
		if (a(iatm)%index==6) then !Carbon
			nbond=sum(bondedmat(iatm,:))
			natt_H=0
			natt_C=0
			do jatm=1,ncenter
				if (bondedmat(iatm,jatm)==1) then
					if (a(jatm)%index==1) then
						natt_H=natt_H+1
						H_list(natt_H)=jatm
					else if (a(jatm)%index==6) then
						natt_C=natt_C+1
					end if
				end if
			end do
			!sp3 or methylene carbon, its charge should be fitted at stage 2 of standard RESP
			if (nbond==4.or.(natt_H==2.and.natt_C==1)) then
				nCHlist=nCHlist+1
				CHlist(nCHlist)=iatm
				neqvlist_H=neqvlist_H+1
				eqvlistlen_H(neqvlist_H)=1
				eqvlist_H(1,neqvlist_H)=iatm
				if (natt_H>0) then !Hydrogens attached to such carbon should have equivalent constraint
					neqvlist_H=neqvlist_H+1
					eqvlistlen_H(neqvlist_H)=natt_H
					do iatt_H=1,natt_H
						nCHlist=nCHlist+1
						CHlist(nCHlist)=H_list(iatt_H)
						eqvlist_H(iatt_H,neqvlist_H)=H_list(iatt_H)
					end do
				end if
			end if
		end if 
	end do
	!If there are atoms have not appeared in the equivalence constraint list, add them to a slot
	do icen=1,ncenter
		if (all(eqvlist_H/=icen)) then
			neqvlist_H=neqvlist_H+1
			eqvlistlen_H(neqvlist_H)=1
			eqvlist_H(1,neqvlist_H)=icen
		end if
	end do
    if (ieqvcons==3) then !Export the generated eqv. const.
        open(20,file="eqvcons_H.txt",status="replace")
        do itmp=1,neqvlist_H
            if (eqvlistlen_H(itmp)>1) then
                do jtmp=1,eqvlistlen_H(itmp)-1
                     write(20,"(i6,',')",advance='no') eqvlist_H(jtmp,itmp)
                end do
                write(20,"(i6)") eqvlist_H(jtmp,itmp)
            end if
        end do
        close(20)
        goto 30
    end if
end if


!Setting up charge constraint
if (ichgcons==1) then !Load setting from plain text file
	write(*,"(' Loading charge constraint setting from ',a)") trim(chgconsfilepath)
	open(10,file=chgconsfilepath,status="old")
	nchgcons=totlinenum(10,1) !The number of charge constraint terms
	allocate(chgconsnatm(nchgcons),chgconsval(nchgcons),chgconsatm(nfitcen,nchgcons))
	rewind(10)
	do icons=1,nchgcons
		read(10,"(a)") c2000tmp
		isep=index(trim(c2000tmp),' ',back=.true.)
		read(c2000tmp(isep+1:),*) chgconsval(icons)
		call str2arr(c2000tmp(:isep-1),ntmp)
		chgconsnatm(icons)=ntmp
		call str2arr(c2000tmp(:isep-1),ntmp,chgconsatm(1:ntmp,icons))
		write(*,"(' Charge constraint',i4,':',i4,' atoms, charge:',f12.6)") icons,ntmp,chgconsval(icons)
	end do
	close(10)
else !No charge constraint
	nchgcons=0
	allocate(chgconsnatm(nchgcons),chgconsval(nchgcons),chgconsatm(nfitcen,nchgcons))
	write(*,*) "No charge constraint is imposed in this stage"
end if


!Setting up equivalence constraint
!First assume that no equivalence constraint is imposed
neqvlist=nfitcen
eqvlistlen=1
forall(i=1:neqvlist) eqvlist(1,i)=i
if (ieqvcons==1) then !Employ equivalence setting from plain text file
	eqvlist=0
	write(*,"(' Loading equivalence constraint setting from ',a)") trim(eqvconsfilepath)
	open(10,file=eqvconsfilepath,status="old")
	neqvlist=totlinenum(10,1)
	rewind(10)
	do ieqv=1,neqvlist
		read(10,"(a)") c2000tmp
		call str2arr(c2000tmp,ntmp)
		eqvlistlen(ieqv)=ntmp
		call str2arr(c2000tmp,ntmp,eqvlist(1:ntmp,ieqv))
	end do
	close(10)
	!If there are atoms have not appeared in the equivalence constraint list, add them to a slot
	do icen=1,nfitcen
		if (all(eqvlist/=icen)) then
			neqvlist=neqvlist+1
			eqvlistlen(neqvlist)=1
			eqvlist(1,neqvlist)=icen
		end if
	end do
else if (ieqvcons==2) then !Impose equivalence constraint on hydrogens in each CH2 and CH3 group for one-stage fitting
    if (isel==1) then !Standard two-stage fitting
        continue !Such a constraint will be imposed later in the second fitting stage
    else if (isel==2) then !One-stage fitting
        neqvlist=neqvlist_H
	    eqvlistlen(1:neqvlist_H)=eqvlistlen_H(1:neqvlist_H)
	    eqvlist(1:size(eqvlist_H,1),1:neqvlist_H)=eqvlist_H(:,1:neqvlist_H)
        if (naddcen>0) then !No constraint for additional centers
            do ieqv=1,naddcen
                neqvlist=neqvlist+1
                eqvlistlen(neqvlist)=1
                eqvlist(1,neqvlist)=ncenter+ieqv
            end do
        end if
    end if
end if

!write(*,*) neqvlist,nfitcen
!do ieqv=1,neqvlist
!    write(*,*) eqvlist(1:eqvlistlen(ieqv),ieqv)
!end do
!pause
call showeqvcons(neqvlist,nfitcen,eqvlistlen,eqvlist)
write(*,*)


!------ Start charge fitting now!
!------ Start charge fitting now!
if (iloadgau==0.and.igridtype==3) then
	iusewei=1
	nweipt=maxESPpt
else
	iusewei=0
	nweipt=1
end if
!Do first step of standard RESP fitting
if (isel==1) then
	write(*,*) "**** Stage 1: RESP fitting under weak hyperbolic penalty"
	call RESPiter(hyper_a_1,hyper_b,nconf,confweight,nfitcen,fitcen,maxESPpt,nESPpt,ESPpt,ESPptval,&
	atmchg_stage1,nchgcons,chgconsnatm,chgconsatm,chgconsval,neqvlist,eqvlistlen,eqvlist,iESPtype,maxRESPiter,RESPconv,&
	iusewei,nweipt,ESPptwei)
else if (isel==2) then !One-stage ESP fitting	
	write(*,*) "One-stage restrainted ESP fitting iteration has started"
	call RESPiter(hyper_a,hyper_b,nconf,confweight,nfitcen,fitcen,maxESPpt,nESPpt,ESPpt,ESPptval,&
	atmchg,nchgcons,chgconsnatm,chgconsatm,chgconsval,neqvlist,eqvlistlen,eqvlist,iESPtype,maxRESPiter,RESPconv,&
	iusewei,nweipt,ESPptwei)
end if

!Do second step of standard RESP fitting
if (isel==1) then
	write(*,*)
	write(*,*) "**** Stage 2: RESP fitting under strong hyperbolic penalty"
	if (nCHlist>0) then
		!Equivalence constraint: Hydrogens in -CH3, =CH2, -CH2-
        neqvlist=neqvlist_H
	    eqvlistlen(1:neqvlist_H)=eqvlistlen_H(1:neqvlist_H)
	    eqvlist(1:size(eqvlist_H,1),1:neqvlist_H)=eqvlist_H(:,1:neqvlist_H)
        if (naddcen>0) then !No constraint for additional centers
            do ieqv=1,naddcen
                neqvlist=neqvlist+1
                eqvlistlen(neqvlist)=1
                eqvlist(1,neqvlist)=ncenter+ieqv
            end do
        end if
		call showeqvcons(neqvlist,nfitcen,eqvlistlen,eqvlist)
		write(*,*) "Fitting objects: sp3 carbons, methyl carbons and hydrogens attached to them"
		write(*,*) "Indices of these atoms:"
		do i=1,nCHlist
			write(*,"(i5,a)",advance='no') CHlist(i),a(CHlist(i))%name
			if (mod(i,10)==0) write(*,*)
		end do
		
		deallocate(chgconsatm,chgconsnatm,chgconsval)
		nchgcons=nfitcen-nCHlist
		allocate(chgconsnatm(nchgcons),chgconsval(nchgcons),chgconsatm(nfitcen,nchgcons))
		chgconsnatm=1
		icons=0
		do icen=1,nfitcen
			if (all(CHlist(1:nCHlist)/=icen)) then !Charge of this atom should be fixed
				icons=icons+1
				chgconsval(icons)=atmchg_stage1(icen)
				chgconsatm(1,icons)=icen
			end if
		end do
		!If current folder has chgcons_stage2.txt, then export constrainted charges in the RESP stage 2 to this file
		inquire(file="chgcons_stage2.txt",exist=alive)
		if (alive) then
			open(10,file="chgcons_stage2.txt",status="replace")
			do idx=1,icons
				write(10,"(i6,f12.6)") chgconsatm(1,idx),chgconsval(idx)
			end do
			close(10)
			write(*,"(/,a)") " The charges that kept fixed at stage 2 of RESP fitting &
			&has been written to chgcons_stage2.txt in current folder"
		end if
		
		write(*,*)
		call RESPiter(hyper_a_2,hyper_b,nconf,confweight,nfitcen,fitcen,maxESPpt,nESPpt,ESPpt,ESPptval,&
		atmchg,nchgcons,chgconsnatm,chgconsatm,chgconsval,neqvlist,eqvlistlen,eqvlist,iESPtype,maxRESPiter,RESPconv,&
		iusewei,nweipt,ESPptwei)
	else
		write(*,*) "Stage 2 of standard RESP fitting is skipped since no atom needs to be fitted"
		atmchg=atmchg_stage1
	end if
	
end if


!Output summary
write(*,*)
write(*,*) "  Center       Charge"
do icen=1,nfitcen
    if (icen<=ncenter) then
    	write(*,"(i6,'(',a,')',f15.10)") icen,ind2name(a(icen)%index),atmchg(icen)
    else
        write(*,"(i6,'(',a,')',f15.10)") icen,"X ",atmchg(icen)
    end if
end do
write(*,"(' Sum of charges:',f15.10)") sum(atmchg)

!Calculate RMSE and RRMSE
weiRMSE=0;weiRRMSE=0
do iconf=1,nconf
	RMSE=0D0
	vref2sum=0D0
	wsum_conf=0D0
	do ipt=1,nESPpt(iconf)
		atmchgesp=0D0
		do icen=1,nfitcen
			dis=dsqrt( sum((ESPpt(:,ipt,iconf)-fitcen(:,icen,iconf))**2) )
			atmchgesp=atmchgesp+atmchg(icen)/dis
		end do
		if (iusewei==1) then
			wpt_tmp=ESPptwei(ipt,iconf)
			RMSE=RMSE+wpt_tmp*(ESPptval(ipt,iconf)-atmchgesp)**2
			vref2sum=vref2sum+wpt_tmp*ESPptval(ipt,iconf)**2
			wsum_conf=wsum_conf+wpt_tmp
		else
			RMSE=RMSE+(ESPptval(ipt,iconf)-atmchgesp)**2
			vref2sum=vref2sum+ESPptval(ipt,iconf)**2
			wsum_conf=wsum_conf+1D0
		end if
	end do
	RRMSE=dsqrt(RMSE/max(vref2sum,1D-30))
	RMSE=dsqrt(RMSE/max(wsum_conf,1D-30))
	if (nconf>1) then
		write(*,"(' Conformer:',i5,'   RMSE:',f12.6,'   RRMSE:',f12.6)") iconf,RMSE,RRMSE
		weiRMSE=weiRMSE+RMSE*confweight(iconf)
		weiRRMSE=weiRRMSE+RRMSE*confweight(iconf)
	else
		if (iusewei==1) then
			write(*,"(' HLY weighted RMSE:',f12.6,' a.u.   RRMSE:',f12.6)") RMSE,RRMSE
		else
			write(*,"(' RMSE:',f12.6,'   RRMSE:',f12.6)") RMSE,RRMSE
		end if
	end if
end do
if (nconf>1) write(*,"(' Weighted RMSE:',f12.6,'   Weighted RRMSE',f12.6)") weiRMSE,weiRRMSE

!Show fragment charge
if (allocated(frag1)) then
    write(*,"(/,' Fragment charge:',f14.8)") sum(atmchg(frag1))
    write(*,"(' Fragment population:',f14.8)") sum(a(frag1)%charge) - sum(atmchg(frag1))
end if

!Export .chg file
if (nconf==1) then
    if (nfitcen==ncenter) then
        call outatmchg(10,atmchg(:))
    else
        call outallchg(10,atmchg(:),fitcen,nfitcen)    
    end if
else
    write(*,"(/,a)") " Note: Because present calculation involves multiple conformers, the result cannot be exported to .chg file"
end if

deallocate(fitcen,fitcenvdwr,nESPpt,ESPptval,ESPpt,ESPptwei,chgconsatm,chgconsnatm,chgconsval)
deallocate(atmchg,atmchg_stage1,eqvlistlen,eqvlist)

end do maincyc

end subroutine



!!------ Perform RESP iteration
subroutine RESPiter(hyper_a,hyper_b,nconf,confweight,nfitcen,fitcen,maxESPpt,nESPpt,ESPpt,ESPptval,&
atmchg,nchgcons,chgconsnatm,chgconsatm,chgconsval,neqvlist,eqvlistlen,eqvlist,iESPtype,maxiter,convcrit,&
iusewei,nweipt,ESPptwei)
use defvar
use util
implicit real*8 (a-h,o-z)
real*8 hyper_a,hyper_b
integer nconf,nfitcen,maxESPpt,nchgcons,neqvlist,iESPtype,iusewei,nweipt
integer nESPpt(nconf)
real*8 confweight(nconf),fitcen(3,nfitcen,nconf),ESPpt(3,maxESPpt,nconf),ESPptval(maxESPpt,nconf),atmchg(nfitcen),chgconsval(nchgcons)
real*8 ESPptwei(nweipt,nconf)
integer chgconsnatm(nchgcons),chgconsatm(nfitcen,nchgcons),eqvlistlen(nfitcen),eqvlist(500,nfitcen)
real*8,allocatable :: Bvec(:),Amat(:,:),Amat_bk(:,:),Amat_tmp(:,:),Amatinv(:,:),qvec(:),qvec_old(:)
real*8,allocatable :: Asub(:,:),Bsub(:)
real*8,allocatable :: Bveceqv(:),Amateqv(:,:),Amateqvinv(:,:),qveceqv(:) !The counterpart of Amat,Bvec,qvec when considering equivalence contraint
integer maxiter
real*8 convcrit

if (hyper_a==0) then
	write(*,*) "Since restraint strength was set to zero, no iteration will be carried out"
else
	write(*,"(' Convergence criterion:',f14.10)") convcrit
	write(*,"(' Hyperbolic restraint strength (a):',f9.6,'    Tightness (b):',f9.6)") hyper_a,hyper_b
end if

! write(*,*) nESPpt,nconf
! write(*,*) neqvlist,nchgcons,nfitcen
! do ieqv=1,neqvlist
! 	write(*,*) ieqv,eqvlist(1:eqvlistlen(ieqv),ieqv)
! end do
! do icons=1,nchgcons
! 	write(*,*) icons,chgconsatm(1:chgconsnatm(icons),icons),chgconsval(icons)
! end do
! do iconf=1,nconf
! 	write(*,*) iconf,confweight(iconf)
! end do

matdim=nfitcen+nchgcons+1
allocate(Bvec(matdim),Amat(matdim,matdim),Amat_bk(matdim,matdim),Amatinv(matdim,matdim),qvec(matdim),qvec_old(matdim))

!Forming Amat and Bvec via chunked BLAS (supports both unweighted MK/CHELPG and weighted HLY)
Amat=0D0
Bvec=0D0
allocate(Asub(nfitcen,nfitcen),Bsub(nfitcen))
Asub=0D0
Bsub=0D0
do iconf=1,nconf
	call build_ESP_linmat(nfitcen,fitcen(:,:,iconf),nESPpt(iconf),ESPpt(:,1:nESPpt(iconf),iconf),&
		ESPptval(1:nESPpt(iconf),iconf),iusewei,nweipt,ESPptwei(:,iconf),confweight(iconf),Asub,Bsub)
end do
Amat(1:nfitcen,1:nfitcen)=Asub
Bvec(1:nfitcen)=Bsub
deallocate(Asub,Bsub)
Amat(nfitcen+1,:nfitcen)=1D0
Amat(:nfitcen,nfitcen+1)=1D0
do icons=1,nchgcons
	do idx=1,chgconsnatm(icons)
		icen=chgconsatm(idx,icons)
		Amat(icen,nfitcen+1+icons)=1
		Amat(nfitcen+1+icons,icen)=1
	end do
end do
Amat_bk=Amat !Backup, its diagonal terms will be used during RESP calculation

if (iESPtype==1) then !Take nuclei into account
	Bvec(nfitcen+1)=sum(a(:)%charge)-nelec
else if (iESPtype==2) then !Do not take nuclei into account
	Bvec(nfitcen+1)=-nelec
else if (iESPtype==3) then !Electronic transition density
	Bvec(nfitcen+1)=0
end if
do icons=1,nchgcons
	Bvec(nfitcen+1+icons)=chgconsval(icons)
end do

matdimeqv=neqvlist+nchgcons+1
allocate(Amateqv(matdimeqv,matdimeqv),Amateqvinv(matdimeqv,matdimeqv),Bveceqv(matdimeqv),qveceqv(matdimeqv))
allocate(Amat_tmp(matdimeqv,matdim)) !Used to temporarily store Amat with contracted rows due to eqv. cons.
qvec=0

do iter=1,maxiter
	qvec_old=qvec
	
	!Only diagonal terms have an additional term due to hyperbolic restraint
	do icen=1,nfitcen !Penalty function is only applied to non-hydrogen atoms
        if (icen<=ncenter) then
		    if (a(icen)%index==1) cycle
		end if
        Amat(icen,icen)=Amat_bk(icen,icen)+ hyper_a/dsqrt(qvec(icen)**2+hyper_b**2)
	end do
	
	!Construct matrices with consideration of equivalence constraint
	Amat_tmp=0
	Amateqv=0
	Bveceqv=0
	!Contract row of Amat to form Amat_tmp and meantime contract Bvec to form Bveceqv
	do ieqv=1,neqvlist
		do idx=1,eqvlistlen(ieqv)
			irow=eqvlist(idx,ieqv)
			Amat_tmp(ieqv,:)=Amat_tmp(ieqv,:)+Amat(irow,:)
			Bveceqv(ieqv)=Bveceqv(ieqv)+Bvec(irow)
		end do
	end do
	do idx=1,nchgcons+1
		Amat_tmp(neqvlist+idx,:)=Amat(nfitcen+idx,:)
		Bveceqv(neqvlist+idx)=Bvec(nfitcen+idx)
	end do
	!Contract column of Amat_tmp to form Amateqv
	do ieqv=1,neqvlist
		do idx=1,eqvlistlen(ieqv)
			icol=eqvlist(idx,ieqv)
			Amateqv(:,ieqv)=Amateqv(:,ieqv)+Amat_tmp(:,icol)
		end do
	end do
	do idx=1,nchgcons+1
		Amateqv(:,neqvlist+idx)=Amat_tmp(:,nfitcen+idx)
	end do
	
	!Evaluate and update charges
	if (iusewei==1.and.hyper_a==0D0) then
		call pseudoinverse(Amateqv,Amateqvinv)
	else
		Amateqvinv=invmat(Amateqv,matdimeqv)
	end if
	qveceqv=matmul(Amateqvinv,Bveceqv)
	do ieqv=1,neqvlist
		do idx=1,eqvlistlen(ieqv)
			qvec(eqvlist(idx,ieqv))=qveceqv(ieqv)
		end do
	end do
	
	if (hyper_a==0) exit
	deltamax=maxval(abs(qvec(1:nfitcen)-qvec_old(1:nfitcen)))
	write(*,"(' Iter:',i4,'   Maximum charge variation:',f16.10)") iter,deltamax
	if (deltamax<convcrit) exit
	
end do
if (iter==maxiter+1) then
	write(*,*) "Error: Convergence failed!"
	write(*,*) "Press ENTER button to return"
	read(*,*)
	return
else if (hyper_a/=0) then
	write(*,*) "Successfully converged!"
end if

atmchg=qvec(1:nfitcen)
end subroutine


!!----- Show atom equivalence constraint in ESP fitting
subroutine showeqvcons(neqvlist,nfitcen,eqvlistlen,eqvlist)
use defvar
implicit real*8 (a-h,o-z)
integer neqvlist,nfitcen
integer eqvlistlen(nfitcen),eqvlist(500,nfitcen)
if (any(eqvlistlen(1:neqvlist)>1)) then
	write(*,*) "Atom equivalence constraint imposed in this fitting stage:"
	icons=0
	do ieqv=1,neqvlist
		if (eqvlistlen(ieqv)>1) then
			icons=icons+1
			write(*,"(' Constraint',i4,':')",advance='no') icons
			do idx=1,eqvlistlen(ieqv)
				iatm=eqvlist(idx,ieqv)
                if (iatm<=ncenter) then
				    write(*,"(i5,'(',a,')')",advance='no') iatm,a(iatm)%name
                else
				    write(*,"(i5,'(',a,')')",advance='no') iatm,"X "
                end if
			end do
			write(*,*)
		end if
	end do
else
	write(*,*) "No atom equivalence constraint is imposed in this fitting stage"
end if
end subroutine



!!----------- Generate equivalence list according to point group of provided fragment geometry and write to eqvcons_PG.txt
subroutine genPGeqvcons
use defvar
use util
implicit real*8 (a-h,o-z)
character c2000tmp*2000,pglabel*3,c80tmp*80,selectyn
real*8 coord(3,ncenter)
integer atmlist(ncenter),atmindex(ncenter),classnatm(ncenter),classidx(ncenter,ncenter)
toler=0.03D0 !loose
open(10,file="eqvcons_PG.txt",status="replace")
write(*,"(a)") " Note: You can change the tolerance for detecting point group to e.g. 0.02 by inputting ""t 0.02"". The default tolerance is 0.03. &
&If Multiwfn shows ""ERROR: Too many symmetry operations"", you should set the tolerance to a smaller value and retry"
do while(.true.)
    write(*,*)
    write(*,*) "Input indices of the atoms in the fragment, e.g. 3,6-10,12,14"
    write(*,*) "To add all atoms in the system, input ""a"""
    write(*,*) "To exit, input ""q"""
    read(*,"(a)") c2000tmp
    if (index(c2000tmp,'q')/=0) then
        exit
    else if (index(c2000tmp,'t')/=0) then
        read(c2000tmp,*) c80tmp,toler
        write(*,"(' The tolerance has been set to',f8.4)") toler
    else
        if (index(c2000tmp,'a')/=0) then
            nselatm=ncenter
            forall(iatm=1:ncenter) atmlist(iatm)=iatm
        else
            call str2arr(c2000tmp,nselatm,atmlist)
        end if
        atmindex(1:nselatm)=a(atmlist(1:nselatm))%index
        coord(1,1:nselatm)=a(atmlist(1:nselatm))%x*b2a
        coord(2,1:nselatm)=a(atmlist(1:nselatm))%y*b2a
        coord(3,1:nselatm)=a(atmlist(1:nselatm))%z*b2a
        call PG_eqvatm(nselatm,atmindex(1:nselatm),coord(:,1:nselatm),toler,pglabel,nclass,classnatm(1:nselatm),classidx(1:nselatm,1:nselatm))
        nwrite=count(classnatm(1:nclass)>1)
        !Using loose tolerance, the equivalence atoms can also be detected, but sometimes point group is failed to recognized
        if (pglabel/=" ") then
            write(*,"(' Detected point group: ',a)") pglabel
        else
            !Even in many cases point group cannot be recognized, the symmetry-equivalence atoms are still correctly recognized
            !write(*,*) "Failed to detect point group"
        end if
        if (nwrite==0) then
            write(*,*) "No symmetry-equivalence atoms were found"
            cycle
        end if
        write(*,"(' Number of symmetry-equivalence classes:',i5)") nwrite
        ic=0
        do iclass=1,nclass
            ntmp=classnatm(iclass)
            if (ntmp==1) cycle
            ic=ic+1
            write(*,"(' Class',i5,a,':',i5,' atoms')") ic,' ('//a(classidx(1,iclass))%name//')',ntmp
            do iatm=1,ntmp
                write(*,"(i5)",advance="no") atmlist(classidx(iatm,iclass))
                if (iatm/=ntmp) write(*,"(a)",advance="no") ','
            end do
            write(*,*)
        end do
        write(*,*) "Accept and append to eqvcons_PG.txt in current folder? (y/n)"
        read(*,*) selectyn
        if (selectyn=='y') then
            do iclass=1,nclass
                ntmp=classnatm(iclass)
                if (ntmp==1) cycle
                do iatm=1,ntmp
                    write(10,"(i5)",advance="no") atmlist(classidx(iatm,iclass))
                    if (iatm/=ntmp) write(10,"(a)",advance="no") ','
                end do
                write(10,*)
            end do
            write(*,*) "The constraints have been appended to eqvcons_PG.txt in current folder"
        end if
    end if
end do
close(10)
write(*,*) "Generating eqvcons_PG.txt is finalized!"
end subroutine




!!------------ Calculate MK, CHELPG and HLY charges
! igridtype=1:MK   igridtype=2:CHELPG   igridtype=3:HLY (Hu-Lu-Yang)
! This module does not have wealth of features as RESP routine, but it is very clear and have these special points:
! (1) Support additional fitting center (2) Support external fitting points (3) Fitting points could be exported
! (4) Can calculate TrEsp (transition charge from electrostatic potential), see manual
! (5) Dipole moment constraint is available
subroutine fitESP(igridtype)
use util
use defvar
use functions
implicit real*8 (a-h,o-z)
integer igridtype
character(len=200) addcenfile,extptfile,chgfile,gauoutfilepath,outchgfilepath
character selectyn,c80tmp*80,c2000tmp*2000
integer :: iESPtype=1,ioutfitptval=0,iradiisel=1,idipolecons=0
!About distribution of fitting points
integer :: nMKlayer=4
integer :: MKatmlist(ncenter) !Record index of atoms used to construct MK fitting points
integer :: CHELPGatmlist(ncenter) !Record index of atoms used to construct CHELPG fitting points
integer :: HLYatmlist(ncenter) !Record index of atoms used to construct HLY fitting points
real*8 :: espfitvdwr(nelesupp),sclvdwlayer(100)=(/1.4D0,1.6D0,1.8D0,2D0,(0D0,i=5,100)/)
real*8 :: fitspc=0.566917796573677D0 !0.3/b2a, spacing between grid for CHELPG
real*8 :: extdis=5.29123276802099D0 !2.8/b2a, extend 2.8 Angstrom to each side for CHELPG
real*8 :: MKptdens=1.68017136515525D0 !6D0*b2a**2, 6.0 Angstrom**2 point density per for MK. Multiply by b2a**2 to convert to Bohr**2
!HLY grid and weighting parameters (default: (75,302) Becke grid, built-in H-Lr densities)
integer :: nHLYrad=75,nHLYsph=302,iHLYatmdens=1
real*8 :: HLYsigma=0.8D0,HLYlnrhoref=-9D0,HLYwcut=1D-6
real*8 dipvec(3)
!Arrays used in ESP fitting
real*8,allocatable :: ESPptval(:),ESPpt(:,:),ESPptwei(:),fitcen(:,:) !x/y/z,index
real*8,allocatable :: Bvec(:),Amat(:,:),Amatinv(:,:),qvec(:),Asub(:,:),Bsub(:)
real*8,allocatable :: fitcenvdwr(:)
real*8,allocatable :: cenchg(:) !Final result
real*8,allocatable :: ESPerr(:)
integer :: iusewei,nweipt

interface
    subroutine setHLYpt(nfitcen,fitcen,nHLYrad,nHLYsph,HLYsigma,HLYlnrhoref,HLYwcut,iHLYatmdens,&
        nHLYatoms,HLYatmlist,nESPpt,ESPpt,ESPptwei)
        integer,intent(in) :: nfitcen,nHLYrad,nHLYsph,iHLYatmdens,nHLYatoms,HLYatmlist(nHLYatoms)
        real*8,intent(in) :: fitcen(3,nfitcen),HLYsigma,HLYlnrhoref,HLYwcut
        integer,intent(out) :: nESPpt
        real*8,allocatable,intent(out) :: ESPpt(:,:),ESPptwei(:)
    end subroutine
end interface

if (.not.allocated(b).and.ifiletype/=4) then
    write(*,"(a)") " Error: Your input file does not contain wavefunction information at all, &
    &evidently the electrostatic potential fitted charges cannot be calculated! You should use &
    &e.g. .wfn/wfx/mwfn/fch/molden... as input file, see Section 2.5 of Multiwfn manual"
    write(*,*) "Press ENTER button to return"
    read(*,*)
    return
end if

if (igridtype==3) then
    write(*,*) "Citation of HLY method: H. Hu, Z. Lu, W. Yang, J. Chem. Theory Comput., 3, 1004-1013 (2007)"
end if

iaddcen=0 !If give additional centers
naddcen=0
iuseextpt=0 !If use external points
iskipespcalc=0 !If read ESP from external file directly rather than calculate here
iloadgau=0
iloadchg=0
nMKatoms=ncenter !The number of atoms used to construct MK fitting points
nCHELPGatoms=ncenter !The number of atoms used to construct CHELPG fitting points
nHLYatoms=ncenter !The number of atoms used to construct HLY fitting points
forall(i=1:ncenter) MKatmlist(i)=i
forall(i=1:ncenter) CHELPGatmlist(i)=i
forall(i=1:ncenter) HLYatmlist(i)=i

10 do while(.true.)
	write(*,*)
	if (igridtype==1) write(*,*) "            -------------- Calculation of MK charges --------------"
	if (igridtype==2) write(*,*) "            ------------ Calculation of CHELPG charges ------------"
	if (igridtype==3) write(*,*) "            -------------- Calculation of HLY charges -------------"
	if (iloadchg==0) write(*,*) "-3 Toggle using atomic charges in external file, current: No"
	if (iloadchg==1) write(*,*) "-3 Toggle using atomic charges in external file, current: Yes"
	if (iaddcen==0) write(*,*) "-2 Toggle loading additional fitting centers from external file, current: No"
	if (iaddcen==1) write(*,*) "-2 Toggle loading additional fitting centers from external file, current: Yes"
	if (iuseextpt==0) write(*,*) "-1 Toggle using fitting points in external file, current: No"
	if (iuseextpt==1) write(*,*) "-1 Toggle using fitting points in external file, current: Yes"
	write(*,*) "0 Return"
	write(*,*) "1 Start calculation!"
	if (iuseextpt==0) then
		if (igridtype==1) then
			write(*,"(' 2 Set number of points per Angstrom^2, current:',f10.3)") MKptdens/b2a**2 !Temporary convert to Angstrom**2 for convention
			write(*,"(' 3 Set number and scale factors of layers of MK fitting points')")
			if (nMKatoms==ncenter) then
				write(*,*) "4 Choose the atoms used for generating fitting points, current: All atoms"
			else
				write(*,"(a,i5,a)") " 4 Choose the atoms used for generating fitting points, current:",nMKatoms," atoms"
			end if
		else if (igridtype==2) then
			write(*,"(' 2 Set grid spacing, current:',f7.3,' Bohr (',f7.3,' Angstrom)')") fitspc,fitspc*b2a
			write(*,"(' 3 Set box extension, current:',f7.3,' Bohr (',f7.3,' Angstrom)')") extdis,extdis*b2a
			if (nCHELPGatoms==ncenter) then
				write(*,*) "4 Choose the atoms used for generating fitting points, current: All atoms"
			else
				write(*,"(a,i5,a)") " 4 Choose the atoms used for generating fitting points, current:",nCHELPGatoms," atoms"
			end if
		else if (igridtype==3) then
			write(*,"(' 2 Set number of integration points, current: (',i0,',',i0,')')") nHLYrad,nHLYsph
			if (iHLYatmdens==1) then
				write(*,*) "3 Choose atomic density source, current: Multiwfn built-in (H-Lr)"
			else
				write(*,*) "3 Choose atomic density source, current: HLY paper Table 1 (H,C,N,O,P,S)"
			end if
			if (nHLYatoms==ncenter) then
				write(*,*) "4 Choose the atoms used for generating fitting points, current: All atoms"
			else
				write(*,"(a,i5,a)") " 4 Choose the atoms used for generating fitting points, current:",nHLYatoms," atoms"
			end if
		end if
	end if
	if (iESPtype==1) write(*,*) "5 Choose ESP type, current: Nuclear + Electronic"
	if (iESPtype==2) write(*,*) "5 Choose ESP type, current: Electronic"
	if (iESPtype==3) write(*,*) "5 Choose ESP type, current: Transition electronic"
	if (ioutfitptval==0) write(*,*) "6 Toggle if exporting fitting points with ESP after the task, current: No"
	if (ioutfitptval==1) write(*,*) "6 Toggle if exporting fitting points with ESP after the task, current: Yes"
	if (igridtype/=3) then
	 	if (iloadgau==0) write(*,"(a)") " 7 Toggle if reading fitting points and ESP values from Gaussian output file of pop=MK/CHELPG task with IOp(6/33=2), current: No"
	 	if (iloadgau==1) write(*,"(a)") " 7 Toggle if reading fitting points and ESP values from Gaussian output file of pop=MK/CHELPG task with IOp(6/33=2), current: Yes"
	end if
 	if (idipolecons==0) write(*,"(a)") " 8 Toggle if exactly reproducing dipole moment, current: No"
 	if (idipolecons==1) write(*,"(a)") " 8 Toggle if exactly reproducing dipole moment, current: Yes"
	if (igridtype/=3) then
		if (iradiisel==1) write(*,*) "10 Choose the atomic radii used in fitting, current: Automatic"
		if (iradiisel==2) write(*,*) "10 Choose the atomic radii used in fitting, current: Scaled UFF"
		if (iradiisel==3) write(*,*) "10 Choose the atomic radii used in fitting, current: Customized"
	end if
	read(*,*) isel
	
	if (isel==-3) then
		if (iloadchg==1) then
			iloadchg=0
		else
			write(*,*) "Input the path of the .chg file containing atomic charges, e.g. C:\H2O.chg"
			do while(.true.)
				read(*,"(a)") chgfile
				inquire(file=chgfile,exist=alive)
				if (alive) exit
				write(*,*) "Cannot find the file, input again"
			end do
			iloadchg=1
			write(*,"(a)") " OK, the atomic charges contained in this file will be directly used and no ESP fitting charges will be yielded"
		end if
	else if (isel==-2) then
		if (iaddcen==1) then
			iaddcen=0
		else
			write(*,"(a)") " Input the path of the file recording coordinates of additional fitting centers, e.g. C:\ll_sunshine\Riko.txt"
			do while(.true.)
				read(*,"(a)") addcenfile
				inquire(file=addcenfile,exist=alive)
				if (alive) exit
				write(*,*) "Cannot find the file, input again"
			end do
			iaddcen=1
			write(*,*) "Done!"
		end if
	else if (isel==-1) then
		if (iuseextpt==1) then
			iuseextpt=0
		else
			write(*,"(a)") " Input the path of the file recording coordinates of ESP fitting points, e.g. C:\ll_sunshine\yohane.txt"
			do while(.true.)
				read(*,"(a)") extptfile
				inquire(file=extptfile,exist=alive)
				if (alive) exit
				write(*,*) "Cannot find the file, input again"
			end do
			iuseextpt=1
			write(*,*) "OK, the points recorded in this file will be used as fitting points"
		end if
	else if (isel==0) then
		Return
	else if (isel==1) then
		exit
	else if (isel==2) then
		if (igridtype==1) then
			write(*,*) "Input a number (in per Angstrom^2), e.g. 6.0"
			read(*,*) MKptdens
			MKptdens=MKptdens*b2a**2 !Convert to per Bohr^2
		else if (igridtype==2) then
			write(*,*) "Input a value in Bohr, e.g. 0.5"
			read(*,*) fitspc
		else if (igridtype==3) then
			call setHLYgrid(nHLYrad,nHLYsph)
		end if
	else if (isel==3) then
		if (igridtype==1) then
			write(*,*) "Current layers of MK fitting points:"
			do ilayer=1,nMKlayer
				write(*,"(' Layer',i3,':',f8.4)") ilayer,sclvdwlayer(ilayer)
			end do
			nMKlayer=0
			write(*,*)
			do while(.true.)
				nMKlayer=nMKlayer+1
				write(*,"(' Input scale factor (w.r.t atomic vdW radius) for layer',i4)") nMKlayer
				write(*,*) "If input ""q"", the setting will be finished"
				if (sclvdwlayer(nMKlayer)/=0) write(*,"(' If pressing ENTER button directly, current value',f8.4,' will be retained')") sclvdwlayer(nMKlayer)
				read(*,"(a)") c80tmp
				if (index(c80tmp,'q')/=0) then
					sclvdwlayer(nMKlayer:)=0
					nMKlayer=nMKlayer-1
					exit
				end if
				if (c80tmp/=" ") read(c80tmp,*) sclvdwlayer(nMKlayer)
			end do
			write(*,*) "Current layer of MK fitting points:"
			do ilayer=1,nMKlayer
				write(*,"(' Layer',i3,'  Scale factor:',f8.4)") ilayer,sclvdwlayer(ilayer)
			end do
		else if (igridtype==2) then
			write(*,*) "Input a value in Bohr, e.g. 6.5"
			read(*,*) extdis
		else if (igridtype==3) then
			write(*,*) "Choose atomic electron density source for HLY weighting function W(r):"
			write(*,"(a)") " 1 Multiwfn built-in spherically averaged atomic densities (H-Lr, recommended, analogous to Gaussian HLYGAt)"
			write(*,"(a)") " 2 Multi-exponential fits in Table 1 of HLY 2007 paper (H, C, N, O, P, S; falls back to built-in for other elements)"
			read(*,*) iHLYatmdens
			if (iHLYatmdens/=1.and.iHLYatmdens/=2) iHLYatmdens=1
		end if
	else if (isel==4) then
        if (igridtype==1) then
		    write(*,*) "Input the indices of the atoms used to construct MK fitting points"
		    write(*,*) "e.g. 1-5,8,10-12"
		    read(*,"(a)") c2000tmp
		    call str2arr(c2000tmp,nMKatoms,MKatmlist)
        else if (igridtype==2) then
		    write(*,*) "Input the indices of the atoms used to construct CHELPG fitting points"
		    write(*,*) "e.g. 1-5,8,10-12"
		    read(*,"(a)") c2000tmp
		    call str2arr(c2000tmp,nCHELPGatoms,CHELPGatmlist)
        else if (igridtype==3) then
		    write(*,*) "Input the indices of the atoms used to construct HLY fitting points"
		    write(*,*) "e.g. 1-5,8,10-12"
		    read(*,"(a)") c2000tmp
		    call str2arr(c2000tmp,nHLYatoms,HLYatmlist)
        end if
		write(*,*) "Done!"
	else if (isel==5) then
		write(*,*) "Choose ESP type:"
		write(*,*) "1 Nuclear + Electronic"
		write(*,*) "2 Electronic only"
		write(*,*) "3 Transition electronic (Mainly used for deriving TrEsp charges)"
		read(*,*) iESPtype
	else if (isel==6) then
		if (ioutfitptval==1) then
			ioutfitptval=0
		else if (ioutfitptval==0) then
			ioutfitptval=1
		end if
	else if (isel==7) then
		if (iloadgau==1) then
			iloadgau=0
		else if (iloadgau==0) then
			iloadgau=1
			write(*,"(a)") " Input file path of the Gaussian pop=MK/CHELPG task with IOp(6/33=2) keyword, e.g. C:\tsushima_yoshiko.out. &
			&Note that the geometry used in the Gaussian calculation must be exactly identical to current geometry"
			do while(.true.)
				read(*,"(a)") gauoutfilepath
				inquire(file=gauoutfilepath,exist=alive)
				if (alive) exit
				write(*,*) "Cannot find the file, input again"
			end do
			write(*,"(a)") " OK, ESP fitting points with ESP values will be directly loaded from this file during calculation"
		end if
	else if (isel==8) then
        if (idipolecons==0) then
			idipolecons=1
        else
			idipolecons=0
        end if
	else if (isel==10) then
		write(*,*) "Please choose the way of determining atomic radii:"
		write(*,"(a)") " 1 Automatic (The radii actually used will depend on the way of distributing fitting points)"
		write(*,"(a)") " 2 UFF radii scaled by 1/1.2, defined for entire periodic table"
		write(*,"(a)") " 3 Customized (The radii will be loaded from external file during fitting)"
		read(*,*) iradiisel
	end if
end do


!Generate fitting centers, fitting points and calculate ESP value using internal code
if (iloadgau==0) then
	!Set and check sanity of vdW radii used in fitting (not needed for HLY)
	espfitvdwr=-1
	if (igridtype/=3) then
		if (iradiisel==1) then
			call setESPfitvdwr(igridtype,espfitvdwr)
		else if (iradiisel==2) then !Scaled UFF
			call setESPfitvdwr(0,espfitvdwr)
		else if (iradiisel==3) then !Customize radii
			call setESPfitvdwr(-1,espfitvdwr)
		end if
	else
		espfitvdwr=0D0
	end if

	!Set total number of fitting centers
	naddcen=0
	if (iaddcen==1) then !Load additional fitting centers
		open(10,file=addcenfile,status="old")
		read(10,*) naddcen
	end if
	nfitcen=ncenter+naddcen
	allocate(fitcen(3,nfitcen),fitcenvdwr(nfitcen))
	!Generate positions and vdW radii of fitting centers
	do iatm=1,ncenter
		fitcen(1,iatm)=a(iatm)%x
		fitcen(2,iatm)=a(iatm)%y
		fitcen(3,iatm)=a(iatm)%z
		fitcenvdwr(iatm)=espfitvdwr(a(iatm)%index) !vdW radius for each fitting center
	end do
	if (iaddcen==1) then
		do icen=ncenter+1,ncenter+naddcen
			read(10,*) fitcen(:,icen)
			fitcen(:,icen)=fitcen(:,icen)/b2a
			fitcenvdwr(icen)=0 !The important thing is reproducing ESP on molecular surface, therefore extra point should not affect construction of fitting points
! 			write(*,"(' Please input radius for extra fitting center',i4,' (Bohr), e.g. 0.4')") icen
! 			read(*,*) fitcenvdwr(icen)
		end do
		close(10)
        write(*,*) "Coordinate of loaded additional fitting centers (Angstrom):"
        do icen=1,naddcen
            write(*,"(i6,3f12.6)") icen,fitcen(:,ncenter+icen)*b2a
        end do
	end if

	!Generate position of fitting points
	write(*,*)
	iusewei=0
	if (iuseextpt==0) then !Count number and generate coordinates of fitting points
		if (igridtype==1) then !MK
			allocate(ESPpt(3,0)) !Temporarily assign a minimal length
			call setMKpt(1,nfitcen,fitcen,fitcenvdwr,nESPpt,ESPpt,sclvdwlayer,MKptdens,nMKlayer,nMKatoms,MKatmlist) !The returned nESPpt is upper limit
			deallocate(ESPpt);allocate(ESPptval(nESPpt),ESPpt(3,nESPpt),ESPptwei(1))
			ESPptwei=1D0
			call setMKpt(2,nfitcen,fitcen,fitcenvdwr,nESPpt,ESPpt,sclvdwlayer,MKptdens,nMKlayer,nMKatoms,MKatmlist)
		else if (igridtype==2) then !CHELPG
			allocate(ESPpt(3,0)) !Temporarily assign a minimal length
			call setCHELPGpt(1,nfitcen,fitcen,fitcenvdwr,nESPpt,ESPpt,extdis,fitspc,nCHELPGatoms,CHELPGatmlist) !Return actual nESPpt
			deallocate(ESPpt);allocate(ESPptval(nESPpt),ESPpt(3,nESPpt),ESPptwei(1))
			ESPptwei=1D0
			call setCHELPGpt(2,nfitcen,fitcen,fitcenvdwr,nESPpt,ESPpt,extdis,fitspc,nCHELPGatoms,CHELPGatmlist)
		else if (igridtype==3) then !HLY
			call setHLYpt(nfitcen,fitcen,nHLYrad,nHLYsph,HLYsigma,HLYlnrhoref,HLYwcut,iHLYatmdens,&
				nHLYatoms,HLYatmlist,nESPpt,ESPpt,ESPptwei)
			if (nESPpt<=0) then
				write(*,*) "Error: No HLY fitting points survived screening! Try reducing weight cutoff."
				deallocate(ESPpt,ESPptwei,fitcen)
				if (allocated(fitcenvdwr)) deallocate(fitcenvdwr)
				goto 10
			end if
			allocate(ESPptval(nESPpt))
			iusewei=1
		end if
	else if (iuseextpt==1) then !Directly use fitting points in external file. The ESP values may or may not be provided in the file
		open(10,file=extptfile,status="old")
		read(10,*) nESPpt
		if (nESPpt<0) then
			iskipespcalc=1 !If the number of fitting points is negative, that means the fourth column records ESP value and needn't to be recalculated
			write(*,*) "ESP value of all fitting points are read from external file directly"
		end if
		nESPpt=abs(nESPpt)
		write(*,"(' Total number of fitting points used:',i10)") nESPpt
		allocate(ESPptval(nESPpt),ESPpt(3,nESPpt),ESPptwei(1))
		ESPptwei=1D0
		do i=1,nESPpt
			if (iskipespcalc==0) read(10,*) ESPpt(:,i)
			if (iskipespcalc==1) read(10,*) ESPpt(:,i),ESPptval(i)
		end do
		close(10)
	end if

	!Generate ESP value of fitting points
	if (iskipespcalc==0) call fitESP_calcESP(1,iESPtype,nESPpt,ESPpt,ESPptval,filename)

else !Reading ESP and coordinates of fitting points from Gaussian Iop(6/33=2) output. File containing geometry must be loaded to provide atom coordinates
	iusewei=0
	write(*,"(a)") " Loading ESP data from "//trim(gauoutfilepath)
	call loadgauESP_num(gauoutfilepath,nfitcen,nESPpt)
	allocate(fitcen(3,nfitcen),ESPptval(nESPpt),ESPpt(3,nESPpt),ESPptwei(1))
	ESPptwei=1D0
	call loadgauESP(gauoutfilepath,nfitcen,fitcen,nESPpt,ESPpt,ESPptval)
end if

if (idipolecons==1) then
    write(*,"(/,a)") " Calculating dipole moment based on wavefunction..."
    dipvec=0
    do iatm=1,ncenter
        dipvec(1)=dipvec(1)+a(iatm)%x*a(iatm)%charge
        dipvec(2)=dipvec(2)+a(iatm)%y*a(iatm)%charge
        dipvec(3)=dipvec(3)+a(iatm)%z*a(iatm)%charge
    end do
    call genPprim
    call genMultipoleprim
    do idir=1,3
		dipvec(idir)=dipvec(idir)+sum(Dprim(idir,:,:)*Ptot_prim(:,:))
    end do
    write(*,"(' Dipole moment (a.u.): ',3f14.6)") dipvec(:)
    write(*,"(' Dipole moment (Debye):',3f14.6)") dipvec(:)*au2debye
    deallocate(Dprim)
end if

allocate(cenchg(nfitcen))
if (iloadchg==0) then
	!Calculate ESP fitting charges. See original paper of MK for detail of algorithem
	if (idipolecons==0) then !Common case
		matdim=nfitcen+1
    else
		ndipcons=0
        devthres=1D-3
        ixdipcons=0;iydipcons=0;izdipcons=0
        if ((maxval(a%x)-minval(a%x))>devthres) then
			write(*,*) "X component of dipole moment will be constrained"
            ndipcons=ndipcons+1
            ixdipcons=1
        end if
        if ((maxval(a%y)-minval(a%y))>devthres) then
			write(*,*) "Y component of dipole moment will be constrained"
            ndipcons=ndipcons+1
            iydipcons=1
        end if
        if ((maxval(a%z)-minval(a%z))>devthres) then
			write(*,*) "Z component of dipole moment will be constrained"
            ndipcons=ndipcons+1
            izdipcons=1
        end if
		matdim=nfitcen+1+ndipcons
    end if
	allocate(Bvec(matdim),Amat(matdim,matdim),Amatinv(matdim,matdim),qvec(matdim))
	!Forming Amat and Bvec via chunked BLAS (handles both unweighted MK/CHELPG and weighted HLY)
	Amat=0D0
	Bvec=0D0
	allocate(Asub(nfitcen,nfitcen),Bsub(nfitcen))
	Asub=0D0
	Bsub=0D0
	nweipt=1
	if (iusewei==1) nweipt=nESPpt
	call build_ESP_linmat(nfitcen,fitcen,nESPpt,ESPpt,ESPptval,iusewei,nweipt,ESPptwei,1D0,Asub,Bsub)
	Amat(1:nfitcen,1:nfitcen)=Asub
	Bvec(1:nfitcen)=Bsub
	deallocate(Asub,Bsub)
	Amat(nfitcen+1,1:nfitcen)=1D0
	Amat(1:nfitcen,nfitcen+1)=1D0
    if (idipolecons==1) then
		iadd=1
        if (ixdipcons==1) then
			iadd=iadd+1
			Amat(1:nfitcen,nfitcen+iadd)=a(1:nfitcen)%x
			Amat(nfitcen+iadd,1:nfitcen)=a(1:nfitcen)%x
        end if
        if (iydipcons==1) then
			iadd=iadd+1
			Amat(1:nfitcen,nfitcen+iadd)=a(1:nfitcen)%y
			Amat(nfitcen+iadd,1:nfitcen)=a(1:nfitcen)%y
        end if
        if (izdipcons==1) then
			iadd=iadd+1
			Amat(1:nfitcen,nfitcen+iadd)=a(1:nfitcen)%z
			Amat(nfitcen+iadd,1:nfitcen)=a(1:nfitcen)%z
        end if
    end if
    !call showmatgau(Amat,form="f10.5")
	if (iESPtype==1) then !Take nuclei into account
		Bvec(nfitcen+1)=sum(a(:)%charge)-nelec !Net charge of the system
	else if (iESPtype==2) then !Do not take nuclei into account
		Bvec(nfitcen+1)=-nelec
	else if (iESPtype==3) then !Electronic transition density
		Bvec(nfitcen+1)=0
	end if
    if (idipolecons==1) then
		iadd=1
        if (ixdipcons==1) then
			iadd=iadd+1
            Bvec(nfitcen+iadd)=dipvec(1)
        end if
        if (iydipcons==1) then
			iadd=iadd+1
            Bvec(nfitcen+iadd)=dipvec(2)
        end if
        if (izdipcons==1) then
			iadd=iadd+1
            Bvec(nfitcen+iadd)=dipvec(3)
        end if
    end if
    !Solving matrix equation (use SVD pseudoinverse for HLY as recommended by Hu, Lu & Yang)
	if (iusewei==1) then
		call pseudoinverse(Amat,Amatinv)
	else
		Amatinv=invmat(Amat,matdim)
	end if
	qvec(:)=matmul(Amatinv,Bvec)
	cenchg(:)=qvec(1:nfitcen)
	deallocate(Bvec,Amat,Amatinv,qvec)
else if (iloadchg==1) then
	!Directly load charges of fitting centers from external files
	write(*,"(a)") " Loading charges of fitting centers from "//trim(chgfile)
	open(10,file=chgfile,status="old")
	do icen=1,nfitcen
		read(10,*) c80tmp,tmp1,tmp2,tmp3,cenchg(icen)
	end do
	close(10)
end if

!Output summary
write(*,*)
write(*,*) "  Center       Charge"
do i=1,ncenter+naddcen
	if (i<=ncenter) then
        write(*,"(i6,'(',a,')',f15.10)") i,ind2name(a(i)%index),cenchg(i)
    else
        write(*,"(i6,'(',a,')',f15.10)") i,"X ",cenchg(i)
    end if
end do
write(*,"(' Sum of charges:',f15.10)") sum(cenchg(1:nfitcen))

xtmp=sum(a(:)%x*cenchg(:))
ytmp=sum(a(:)%y*cenchg(:))
ztmp=sum(a(:)%z*cenchg(:))
write(*,"(/,' Dipole moment from fitted atomic charges (a.u.):')")
write(*,"(' X=',f12.6,'   Y=',f12.6,'   Z=',f12.6,'   Norm=',f12.6,/)") xtmp,ytmp,ztmp,dsqrt(xtmp**2+ytmp**2+ztmp**2)

!Calculate RMSE and RRMSE
if (allocated(ESPerr)) deallocate(ESPerr)
allocate(ESPerr(nESPpt))
RMSE=0D0
vref2sum=0D0
wsum_fit=0D0
do ipt=1,nESPpt
	atmchgesp=0D0
	do icen=1,nfitcen
		dis=dsqrt( sum((ESPpt(:,ipt)-fitcen(:,icen))**2) )
		atmchgesp=atmchgesp+cenchg(icen)/dis
	end do
	ESPerr(ipt)=abs(ESPptval(ipt)-atmchgesp)
	if (iusewei==1) then
		wpt_tmp=ESPptwei(ipt)
		RMSE=RMSE+wpt_tmp*(ESPptval(ipt)-atmchgesp)**2
		vref2sum=vref2sum+wpt_tmp*ESPptval(ipt)**2
		wsum_fit=wsum_fit+wpt_tmp
	else
		RMSE=RMSE+(ESPptval(ipt)-atmchgesp)**2
		vref2sum=vref2sum+ESPptval(ipt)**2
		wsum_fit=wsum_fit+1D0
	end if
end do
RRMSE=dsqrt(RMSE/max(vref2sum,1D-30))
RMSE=dsqrt(RMSE/max(wsum_fit,1D-30))
if (iusewei==1) then
	write(*,*) "Fitting error (HLY weighted):"
else
	write(*,*) "Fitting error:"
end if
write(*,"(' RMSE:',f12.6,' a.u.   RRMSE:',f12.6)") RMSE,RRMSE

!Show fragment charge
if (allocated(frag1)) then
    write(*,"(/,' Fragment charge:',f14.8)") sum(cenchg(frag1))
    write(*,"(' Fragment population:',f14.8)") sum(a(frag1)%charge) - sum(cenchg(frag1))
end if

!Exporting fitting points with ESP values
if (ioutfitptval==1) then
	do while(.true.)
		write(*,*)
		write(*,*) "0 Continue"
		write(*,*) "1 Export fitting points with ESP value to ESPfitpt.txt in current folder"
		write(*,*) "2 Export fitting points with ESP value to ESPfitpt.pqr in current folder"
		write(*,"(a)") " 3 Export fitting points with ESP reproduction error to ESPerr.pqr in current folder"
		read(*,*) ides
		if (ides==0) then
			exit
		else if (ides==1) then
			open(10,file="ESPfitpt.txt",status="replace")
			write(10,*) nESPpt
			if (iusewei==1) then
				do ipt=1,nESPpt
					write(10,"(3f12.6,f14.8,1x,es14.6)") ESPpt(:,ipt),ESPptval(ipt),ESPptwei(ipt)
				end do
				write(*,*) "Done! Fitting points have been exported to ESPfitpt.txt in current folder"
				write(*,"(a)") " All units are in a.u. The first line shows the number of fitting points, &
				&columns 1-3 are X,Y,Z coordinates, column 4 is ESP value, column 5 is HLY quadrature weight"
			else
				do ipt=1,nESPpt
					write(10,"(3f12.6,f14.8)") ESPpt(:,ipt),ESPptval(ipt)
				end do
				write(*,*) "Done! Fitting points have been exported to ESPfitpt.txt in current folder"
				write(*,"(a)") " All units are in a.u. The first line shows the number of fitting points, &
				&the first three columns are X,Y,Z coordinates, the last column corresponds to ESP value"
			end if
			close(10)
		else if (ides==2) then
			open(10,file="ESPfitpt.pqr",status="replace")
			do ipt=1,nESPpt
				write(10,"(a6,i5,1x,a4,1x,a3, 1x,a1,i4,4x,3f8.3,f13.8,f9.3,a2)") &
				"HETATM",ipt,' '//"O "//' ',"MOL",'A',1,ESPpt(:,ipt)*b2a,ESPptval(ipt)*au2kcal,0.1D0,"O "
			end do
			write(*,"(a)") " Done! Fitting points have been exported to ESPfitpt.pqr in current folder. &
			&The ""charge"" column in this file corresponds to ESP value in kcal/mol. The radius column is meaningless"
			close(10)
		else if (ides==3) then
			open(10,file="ESPerr.pqr",status="replace")
			do ipt=1,nESPpt
				write(10,"(a6,i5,1x,a4,1x,a3, 1x,a1,i4,4x,3f8.3,f13.8,f9.3,a2)") &
                "HETATM",ipt,' '//"O "//' ',"MOL",'A',1,ESPpt(:,ipt)*b2a,ESPerr(ipt)*au2kcal,0.1D0,"O "
			end do
			write(*,"(a)") " Done! Fitting points have been exported to ESPerr.pqr in current folder. &
			&The ""charge"" column in this file corresponds to absolute different (in kcal/mol) between the exactly evaluated ESP &
			&and that evaluated based on atomic charges. The radius column is meaningless"
			close(10)
		end if
	end do
end if


!Export .chg file
if (nfitcen==ncenter) then
    call outatmchg(10,cenchg(:))
else
    call outallchg(10,cenchg(:),fitcen,nfitcen)    
end if

deallocate(ESPpt,ESPptval,fitcen)
if (allocated(ESPptwei)) deallocate(ESPptwei)
if (allocated(fitcenvdwr)) deallocate(fitcenvdwr)
deallocate(cenchg)
goto 10 !Return to ESP fitting interface
end subroutine


!!------- Set MK fitting points for present system
!imode=1: Used to get upper limit of number of fitting points (nESPpt), the nESPpt and ESPpt that passed in could be any length
!imode=2: Fill coordinate of ESP fitting points to ESPpt array, in this case the passed-in ESPpt must have enough size
!MKatmlist records the real atoms used to constructing fitting points, nMKatoms is its length
subroutine setMKpt(imode,nfitcen,fitcen,fitcenvdwr,nESPpt,ESPpt,sclvdwlayer,MKptdens,nMKlayer,nMKatoms,MKatmlist)
use defvar
implicit real*8 (a-h,o-z)
integer nfitcen,nESPpt,nMKlayer,MKatmlist(nMKatoms)
real*8 fitcen(3,nfitcen),fitcenvdwr(nfitcen),ESPpt(3,nESPpt),sclvdwlayer(100),MKptdens
real*8,allocatable :: origsphpt(:,:)
if (imode==1) then !Count how many possible ESP points in total, the number is upper limit because some points will be pruned
	nESPpt=0
	do idx=1,nMKatoms !Note that only real atoms will be used to construct fitting points
		icen=MKatmlist(idx)
		do ilayer=1,nMKlayer
			numsphpt=nint(4D0*pi*(fitcenvdwr(icen)*sclvdwlayer(ilayer))**2 *MKptdens)
			nESPpt=nESPpt+numsphpt
		end do
	end do
else
	cutinnerscl=minval(sclvdwlayer(1:nMKlayer)) !If distance between a ESP point and any atom is smaller than this, the point will be discarded
	maxsphpt=nint(4D0*pi*(maxval(fitcenvdwr)*maxval(sclvdwlayer))**2 *MKptdens) !Find maximal possible number of points in unit sphere to allocate temporary origsphpt
	allocate(origsphpt(3,maxsphpt))
	iESPpt=0
	do idx=1,nMKatoms
		icen=MKatmlist(idx)
		do ilayer=1,nMKlayer
			radius=fitcenvdwr(icen)*sclvdwlayer(ilayer)
			numsphpt=nint(4D0*pi*radius**2 *MKptdens)
			call unitspherept(origsphpt,numsphpt) !Input expected number of point in unit sphere, return actual number of points
			origsphpt(:,1:numsphpt)=origsphpt(:,1:numsphpt)*radius
			do idir=1,3
				origsphpt(idir,1:numsphpt)=origsphpt(idir,1:numsphpt)+fitcen(idir,icen) !Move unit sphere to atomic center
			end do
			!Prune out the fitting points lying inside the intermost shell
			do ipt=1,numsphpt
				tmpx=origsphpt(1,ipt)
				tmpy=origsphpt(2,ipt)
				tmpz=origsphpt(3,ipt)
				iok=1
				do icen2=1,ncenter
					if (icen2==icen) cycle
					disptcensq=(fitcen(1,icen2)-tmpx)**2+(fitcen(2,icen2)-tmpy)**2+(fitcen(3,icen2)-tmpz)**2 !Distance between point and center
					if (disptcensq<(fitcenvdwr(icen2)*cutinnerscl)**2) then !Less than vdW RADIUS*cutinner of atom icen2, it should be ommitted
						iok=0
						exit
					end if
				end do
				if (iok==1) then
					iESPpt=iESPpt+1
					ESPpt(1,iESPpt)=tmpx
					ESPpt(2,iESPpt)=tmpy
					ESPpt(3,iESPpt)=tmpz
				end if
			end do
		end do
	end do
	nESPpt=iESPpt
	write(*,"(' Number of MK fitting points used:',i10)") nESPpt
end if
end subroutine

!!------- Set CHELPG fitting points for present system
!imode=1: Used to get number of fitting piints (nESPpt), the nESPpt and ESPpt that passed in could be any length
!imode=2: Fill coordinate of ESP fitting points to ESPpt array, in this case the passed-in ESPpt must have enough size
subroutine setCHELPGpt(imode,nfitcen,fitcen,fitcenvdwr,nESPpt,ESPpt,extdis,fitspc,nCHELPGatoms,CHELPGatmlist)
use defvar
implicit real*8 (a-h,o-z)
integer nfitcen,nESPpt,nCHELPGatoms,CHELPGatmlist(nCHELPGatoms)
real*8 fitcen(3,nfitcen),fitcenvdwr(nfitcen),disptcen(nfitcen)
real*8 ESPpt(3,nESPpt)
xlow=minval(fitcen(1,:))-extdis
xhigh=maxval(fitcen(1,:))+extdis
ylow=minval(fitcen(2,:))-extdis
yhigh=maxval(fitcen(2,:))+extdis
zlow=minval(fitcen(3,:))-extdis
zhigh=maxval(fitcen(3,:))+extdis
xlen=xhigh-xlow
ylen=yhigh-ylow
zlen=zhigh-zlow
nxfit=int(xlen/fitspc)+1
nyfit=int(ylen/fitspc)+1
nzfit=int(zlen/fitspc)+1
if (imode==1) then
	nESPpt=0
	do ix=0,nxfit
		do iy=0,nyfit
            do iz=0,nzfit
				tmpx=xlow+ix*fitspc
				tmpy=ylow+iy*fitspc
				tmpz=zlow+iz*fitspc
                iadd=0
                !If the point is not in the layer, ignore it
				do icen=1,nfitcen
					disptcen(icen)=dsqrt( (fitcen(1,icen)-tmpx)**2+(fitcen(2,icen)-tmpy)**2+(fitcen(3,icen)-tmpz)**2 )
					if (disptcen(icen)<=fitcenvdwr(icen)) exit
				end do
                if (icen==nfitcen+1) then
                    if (any(disptcen<=extdis)) iadd=1
                end if
                !If the point is belonging to an atom that in the given atom list, finally take it into account
                if (iadd==1) then
                    call pointcloseatom(tmpx,tmpy,tmpz,icloseatm)
                    if (any(CHELPGatmlist==icloseatm)) nESPpt=nESPpt+1
                end if
			end do
		end do
	end do
	write(*,"(' Number of CHELPG fitting points used:',i10)") nESPpt
else
	iESPpt=0
	do ix=0,nxfit
		do iy=0,nyfit
			do iz=0,nzfit
				tmpx=xlow+ix*fitspc
				tmpy=ylow+iy*fitspc
				tmpz=zlow+iz*fitspc
                iadd=0
                !If the point is not in the layer, ignore it
				do icen=1,nfitcen
					disptcen(icen)=dsqrt( (fitcen(1,icen)-tmpx)**2+(fitcen(2,icen)-tmpy)**2+(fitcen(3,icen)-tmpz)**2 )
					if (disptcen(icen)<=fitcenvdwr(icen)) exit
				end do
                if (icen==nfitcen+1) then
                    if (any(disptcen<=extdis)) iadd=1
                end if
                !If the point is belonging to an atom that in the given atom list, finally take it into account
                if (iadd==1) then
                    call pointcloseatom(tmpx,tmpy,tmpz,icloseatm)
                    if (any(CHELPGatmlist==icloseatm)) then
					    iESPpt=iESPpt+1
					    ESPpt(1,iESPpt)=tmpx
					    ESPpt(2,iESPpt)=tmpy
					    ESPpt(3,iESPpt)=tmpz
                    end if
                end if
			end do
		end do
	end do
end if
end subroutine


!!------- Prompt user to set radial and Lebedev angular integration points for HLY grid
! Shared by fitESP (igridtype=3) and RESP (igridtype=3).
! Input/Output:
!   nHLYrad, nHLYsph : Number of radial and Lebedev angular integration points per atom (default: 75, 302)
subroutine setHLYgrid(nHLYrad,nHLYsph)
implicit none
integer,intent(inout) :: nHLYrad,nHLYsph
integer :: nrad_try,nsph_try
integer,parameter :: nlebvalid=28
integer,parameter :: lebvalid(nlebvalid)=(/ 6,14,26,38,50,74,86,110,146,170,194,230,266,302,350,434,590,770,&
    974,1202,1454,1730,2030,2354,2702,3074,3470,3890 /)

write(*,*) "Input number of radial and angular integration points, respectively, e.g. 99,590"
write(*,"(a)") " Available angular points: 50, 74, 86, 110, 146, 170, 194, 230, 266, 302, 350, 434, 590, 770, 974..."
read(*,*) nrad_try,nsph_try
if (nrad_try<10) then
	write(*,*) "Error: Number of radial points must be >= 10! Setting unchanged"
else if (.not.any(lebvalid==nsph_try)) then
	write(*,*) "Error: Unsupported Lebedev angular grid order! Setting unchanged"
else
	nHLYrad=nrad_try
	nHLYsph=nsph_try
	write(*,"(' Grid updated to (',i0,',',i0,')')") nHLYrad,nHLYsph
end if
end subroutine



!!------- Generate Hu-Lu-Yang (HLY) 3D quadrature fitting points and combined weights
! Constructs a rotationally invariant Becke multicenter integration grid with HLY weighting:
!   w_eff(r) = w_rad * w_ang * p_Becke(r) * W(r)
!   W(r) = exp( -HLYsigma * (ln(rho_promol(r)) - HLYlnrhoref)^2 )
! Ref: H. Hu, Z. Lu, W. Yang, J. Chem. Theory Comput., 3, 1004-1013 (2007)
!
! Key performance optimizations (preserving numerical accuracy and rotational invariance):
!   1. Radial densities of unique elements present in the molecule are cached once before the parallel loop.
!   2. Inner radial shells where rho_A(r) > rho_max (guaranteed W*w_rad < HLYwcut) and far-outer shells
!      beyond the density support are skipped before generating angular points.
!   3. Promolecular density is accumulated only over spatial neighbors within the density cutoff, with
!      early abort when rho > rho_max, and points failing w_rad*w_ang*W(r) < HLYwcut are discarded
!      BEFORE calling Beckeatmwei_pre (since p_Becke <= 1, this pre-screen is mathematically exact).
!   4. Uses genBecke_precomp + Beckeatmwei_pre from sub.f90 (O(N) memory, K-seed pruning).
!   5. Single-pass OpenMP generation over atoms, packing directly into exact-sized allocatable outputs.
!
! Input:
!   nfitcen, fitcen(3,nfitcen) : Fitting centers in Bohr (real atoms + optional additional centers)
!   nHLYrad, nHLYsph           : Becke radial and Lebedev angular grid orders per atom
!   HLYsigma, HLYlnrhoref      : HLY weighting parameters sigma and ln(rho_ref)
!   HLYwcut                    : Effective quadrature weight cutoff (points with w_eff < HLYwcut are skipped)
!   iHLYatmdens                : 1 = Multiwfn built-in radial density (H-Lr), 2 = Table 1 (H,C,N,O,P,S + fallback)
!   nHLYatoms, HLYatmlist      : Subset of real atoms whose atomic grids are included
! Output:
!   nESPpt                     : Number of surviving HLY fitting points
!   ESPpt(3,nESPpt)            : Cartesian coordinates (Bohr) of surviving fitting points (allocated here)
!   ESPptwei(nESPpt)           : Combined quadrature + HLY weights w_eff (Bohr^3) (allocated here)
subroutine setHLYpt(nfitcen,fitcen,nHLYrad,nHLYsph,HLYsigma,HLYlnrhoref,HLYwcut,iHLYatmdens,&
    nHLYatoms,HLYatmlist,nESPpt,ESPpt,ESPptwei)
use defvar
use util
implicit real*8 (a-h,o-z)
integer,intent(in) :: nfitcen,nHLYrad,nHLYsph,iHLYatmdens,nHLYatoms,HLYatmlist(nHLYatoms)
real*8,intent(in) :: fitcen(3,nfitcen),HLYsigma,HLYlnrhoref,HLYwcut
integer,intent(out) :: nESPpt
real*8,allocatable,intent(out) :: ESPpt(:,:),ESPptwei(:)

!Per-atom buffer for single-pass OpenMP collection
type hly_atmbuf_type
	integer :: npt=0
	real*8,allocatable :: crd(:,:),wei(:)
end type
type(hly_atmbuf_type),allocatable :: atmbuf(:)

!Cached atomic radial densities (built-in Multiwfn tables and HLY Table 1 STO parameters)
real*8 :: potx(nHLYsph),poty(nHLYsph),potz(nHLYsph),potw(nHLYsph)
real*8 :: radr_arr(nHLYrad),radw_arr(nHLYrad)
real*8 :: rhotab(200,0:nelesupp),ele_rcut(0:nelesupp),ele_rcut2(0:nelesupp)
integer :: npttab(0:nelesupp),use_tab1(0:nelesupp)
logical :: ele_present(0:nelesupp)
real*8 :: t1_A(3,0:nelesupp),t1_B(3,0:nelesupp) !Table 1 coefficients A and B (converted to Bohr^-1)
integer :: t1_N(0:nelesupp)
real*8,allocatable :: invRij(:,:),aij(:,:),Rij(:,:)
real*8,allocatable :: loc_crd(:,:),loc_wei(:)
integer,allocatable :: rhonbr(:)
integer :: idx,iatm,jatm,iele,ir,iang,icen,nrhonbr,nloc,ioff,nbuf_cap
real*8 :: radx,radr,radw,maxpotw,w_rad_max,wshell_min,rho_max_sh,rho_self
real*8 :: px,py,pz,w_ang,w_ang_cut,rho_max_pt,rho_min_pt,promol,dist2,rr,val_rho,lnr,Wval,w_pre,p_becke,w_eff
real*8 :: ddx,ddy,ddz,logcut_arg,t1_rcut,rtest,tot_wsum
logical :: ifallback_warn,iok

call walltime(iwt1)

!1. Prepare Lebedev angular grid and Gauss-Chebyshev 2nd-kind + Becke radial grid
call Lebedevgen(nHLYsph,potx,poty,potz,potw)
maxpotw=maxval(potw)
do ir=1,nHLYrad
	radx=cos(ir*pi/(nHLYrad+1))
	radr_arr(ir)=(1D0+radx)/(1D0-radx)
	radw_arr(ir)=2D0*pi/(nHLYrad+1)*(1D0+radx)**2.5D0/(1D0-radx)**3.5D0 *4D0*pi
end do

!2. Initialize HLY 2007 paper Table 1 parameters (B converted from Angstrom^-1 to Bohr^-1 via * b2a)
t1_N=0; t1_A=0D0; t1_B=0D0
!H (N=1)
t1_N(1)=1
t1_A(1,1)=0.384137961D0;   t1_B(1,1)=3.90762643D0*b2a
!C (N=2)
t1_N(6)=2
t1_A(1,6)=166.591448D0;    t1_B(1,6)=29.0603279D0*b2a
t1_A(2,6)=3.23010126D0;    t1_B(2,6)=5.01709331D0*b2a
!N (N=2)
t1_N(7)=2
t1_A(1,7)=256.609200D0;    t1_B(1,7)=31.2114908D0*b2a
t1_A(2,7)=2.58989432D0;    t1_B(2,7)=5.45471548D0*b2a
!O (N=2)
t1_N(8)=2
t1_A(1,8)=243.630909D0;    t1_B(1,8)=26.3836036D0*b2a
t1_A(2,8)=2.53736474D0;    t1_B(2,8)=4.29335839D0*b2a
!P (N=3)
t1_N(15)=3
t1_A(1,15)=2282.83071D0;   t1_B(1,15)=73.7103367D0*b2a
t1_A(2,15)=155.142338D0;   t1_B(2,15)=15.6986998D0*b2a
t1_A(3,15)=1.82194667D0;   t1_B(3,15)=3.38628928D0*b2a
!S (N=3)
t1_N(16)=3
t1_A(1,16)=2736.19302D0;   t1_B(1,16)=78.9192252D0*b2a
t1_A(2,16)=206.867393D0;   t1_B(2,16)=17.4500522D0*b2a
t1_A(3,16)=2.78312612D0;   t1_B(3,16)=3.51974385D0*b2a

!3. Cache radial atomic density tables once for every element present in the system
ele_present=.false.
do iatm=1,ncenter
	iele=a(iatm)%index
	if (iele>=0.and.iele<=nelesupp) ele_present(iele)=.true.
end do

rhotab=0D0; npttab=0; ele_rcut=0D0; ele_rcut2=0D0; use_tab1=0
ifallback_warn=.false.
do iele=1,nelesupp
	if (.not.ele_present(iele)) cycle
	if (iHLYatmdens==2.and.t1_N(iele)>0) then
		use_tab1(iele)=1
		!Find practical outer distance (Bohr) where Table 1 density drops below 1D-12
		ele_rcut(iele)=100D0 !Temporary bound so hly_atmdens evaluates during cutoff search
		t1_rcut=30D0
		do ir=1,300
			rtest=0.1D0*ir
			val_rho=hly_atmdens(iele,rtest)
			if (val_rho<1D-12) then
				t1_rcut=rtest
				exit
			end if
		end do
		ele_rcut(iele)=t1_rcut
	else
		if (iHLYatmdens==2.and.t1_N(iele)==0) then
			if (.not.ifallback_warn) then
				write(*,"(a)") " Note: HLY 2007 Table 1 only reports parameters for H, C, N, O, P, S."
				ifallback_warn=.true.
			end if
			write(*,"(a,a,a)") "       Falling back to Multiwfn built-in radial density for element ",trim(ind2name(iele)),"."
		end if
		if (iele<=103) then
			call genatmraddens(iele,rhotab(:,iele),npttab(iele))
			if (npttab(iele)>0) then
				ele_rcut(iele)=min(atmrhocut(iele),atmradpos(npttab(iele)))
			else
				ele_rcut(iele)=0D0
			end if
		else
			ele_rcut(iele)=0D0
		end if
	end if
	ele_rcut2(iele)=ele_rcut(iele)**2
end do

!4. Precompute Becke pair matrices and interatomic distance matrix once
allocate(invRij(ncenter,ncenter),aij(ncenter,ncenter),Rij(ncenter,ncenter))
call genBecke_precomp(covr,invRij,aij)
Rij=0D0
do iatm=1,ncenter
	do jatm=iatm+1,ncenter
		ddx=a(iatm)%x-a(jatm)%x
		ddy=a(iatm)%y-a(jatm)%y
		ddz=a(iatm)%z-a(jatm)%z
		Rij(jatm,iatm)=dsqrt(ddx*ddx+ddy*ddy+ddz*ddz)
		Rij(iatm,jatm)=Rij(jatm,iatm)
	end do
end do

!5. Single-pass OpenMP generation of screened HLY points and weights over selected atoms
allocate(atmbuf(nHLYatoms))
!$OMP parallel do default(none) &
!$OMP shared(nHLYatoms,HLYatmlist,nHLYrad,nHLYsph,radr_arr,radw_arr,potx,poty,potz,potw,maxpotw,&
!$OMP        a,ncenter,nfitcen,fitcen,HLYsigma,HLYlnrhoref,HLYwcut,ele_rcut,ele_rcut2,&
!$OMP        Rij,invRij,aij,atmbuf,rhotab,npttab,use_tab1,t1_N,t1_A,t1_B,atmradpos) &
!$OMP private(idx,iatm,jatm,iele,ir,iang,icen,radr,radw,w_rad_max,wshell_min,logcut_arg,rho_max_sh,&
!$OMP         rho_self,nrhonbr,rhonbr,px,py,pz,w_ang,w_ang_cut,rho_max_pt,rho_min_pt,promol,dist2,rr,&
!$OMP         lnr,Wval,w_pre,p_becke,w_eff,iok,nloc,nbuf_cap,loc_crd,loc_wei) &
!$OMP num_threads(nthreads) schedule(dynamic)
do idx=1,nHLYatoms
	iatm=HLYatmlist(idx)
	iele=a(iatm)%index
	nbuf_cap=max(2048,min(nHLYrad*nHLYsph,24*nHLYsph))
	allocate(loc_crd(3,nbuf_cap),loc_wei(nbuf_cap),rhonbr(ncenter))
	nloc=0

	do ir=1,nHLYrad
		radr=radr_arr(ir)
		radw=radw_arr(ir)
		w_rad_max=radw*maxpotw

		!Build compact exact spatial neighbor list of other atoms whose density sphere intersects shell radr
		nrhonbr=0
		do jatm=1,ncenter
			if (jatm==iatm) cycle
			if (ele_rcut(a(jatm)%index)<=0D0) cycle
			if (abs(Rij(jatm,iatm)-radr)<ele_rcut(a(jatm)%index)) then
				nrhonbr=nrhonbr+1
				rhonbr(nrhonbr)=jatm
			end if
		end do
		!Exact outer-shell pre-screen: if neither iatm nor any neighbor has density on shell radr, promol == 0
		if (radr>=ele_rcut(iele).and.nrhonbr==0) cycle

		!Exact inner-shell pre-screen: since rho_promol >= rho_A(radr), skip entire shell if rho_A(radr) > rho_max_sh
		if (HLYwcut>0D0.and.w_rad_max>0D0) then
			wshell_min=HLYwcut/w_rad_max
			if (wshell_min>=1D0) cycle
			logcut_arg=-dlog(wshell_min)/HLYsigma
			rho_max_sh=dexp(HLYlnrhoref+dsqrt(logcut_arg))
			rho_self=hly_atmdens(iele,radr)
			if (rho_self>rho_max_sh) cycle
		else
			rho_self=hly_atmdens(iele,radr)
		end if

		do iang=1,nHLYsph
			w_ang=radw*potw(iang)
			if (w_ang<=0D0) cycle
			if (HLYwcut>0D0) then
				w_ang_cut=HLYwcut/w_ang
				if (w_ang_cut>=1D0) cycle
				logcut_arg=dsqrt(-dlog(w_ang_cut)/HLYsigma)
				rho_max_pt=dexp(HLYlnrhoref+logcut_arg)
				rho_min_pt=dexp(HLYlnrhoref-logcut_arg)
				if (rho_self>rho_max_pt) cycle
			else
				rho_max_pt=1D300
				rho_min_pt=1D-300
			end if

			px=a(iatm)%x+radr*potx(iang)
			py=a(iatm)%y+radr*poty(iang)
			pz=a(iatm)%z+radr*potz(iang)

			!Accumulate promolecular density over nearby atoms, aborting early if exceeding rho_max_pt
			promol=rho_self
			do jatm=1,nrhonbr
				icen=rhonbr(jatm)
				dist2=(px-a(icen)%x)**2+(py-a(icen)%y)**2+(pz-a(icen)%z)**2
				if (dist2<ele_rcut2(a(icen)%index)) then
					rr=dsqrt(dist2)
					promol=promol+hly_atmdens(a(icen)%index,rr)
					if (promol>rho_max_pt) exit
				end if
			end do
			if (promol<=rho_min_pt.or.promol>rho_max_pt.or.promol<=1D-300) cycle

			lnr=dlog(promol)
			Wval=dexp(-HLYsigma*(lnr-HLYlnrhoref)**2)
			w_pre=w_ang*Wval
			if (w_pre<HLYwcut) cycle !Exact pre-Becke screen since p_Becke <= 1

			!Evaluate Becke partition weight of atom iatm at (px,py,pz)
			call Beckeatmwei_pre(iatm,px,py,pz,p_becke,3,invRij,aij)
			w_eff=w_pre*p_becke
			if (w_eff<HLYwcut) cycle

			!Guard against 1/r singularity at any fitting center (including additional non-atomic centers)
			iok=.true.
			do icen=1,nfitcen
				dist2=(px-fitcen(1,icen))**2+(py-fitcen(2,icen))**2+(pz-fitcen(3,icen))**2
				if (dist2<1D-8) then
					iok=.false.
					exit
				end if
			end do
			if (.not.iok) cycle

			!Grow local buffer if needed and append surviving point
			if (nloc>=nbuf_cap) call hly_grow_buf(loc_crd,loc_wei,nbuf_cap,nloc)
			nloc=nloc+1
			loc_crd(1,nloc)=px
			loc_crd(2,nloc)=py
			loc_crd(3,nloc)=pz
			loc_wei(nloc)=w_eff
		end do
	end do

	atmbuf(idx)%npt=nloc
	if (nloc>0) then
		allocate(atmbuf(idx)%crd(3,nloc),atmbuf(idx)%wei(nloc))
		atmbuf(idx)%crd(:,1:nloc)=loc_crd(:,1:nloc)
		atmbuf(idx)%wei(1:nloc)=loc_wei(1:nloc)
	end if
	deallocate(loc_crd,loc_wei,rhonbr)
end do
!$OMP end parallel do

!6. Pack per-atom buffers into contiguous output arrays
nESPpt=0
do idx=1,nHLYatoms
	nESPpt=nESPpt+atmbuf(idx)%npt
end do
allocate(ESPpt(3,nESPpt),ESPptwei(nESPpt))
ioff=0
tot_wsum=0D0
do idx=1,nHLYatoms
	nloc=atmbuf(idx)%npt
	if (nloc>0) then
		ESPpt(:,ioff+1:ioff+nloc)=atmbuf(idx)%crd(:,1:nloc)
		ESPptwei(ioff+1:ioff+nloc)=atmbuf(idx)%wei(1:nloc)
		tot_wsum=tot_wsum+sum(atmbuf(idx)%wei(1:nloc))
		ioff=ioff+nloc
		deallocate(atmbuf(idx)%crd,atmbuf(idx)%wei)
	end if
end do
deallocate(atmbuf,invRij,aij,Rij)

call walltime(iwt2)
!write(*,"(' Number of HLY fitting points after weight screening:',i10,'  (raw:',i10,')')") &
!	nESPpt,nHLYatoms*nHLYrad*nHLYsph
!write(*,"(' Integral of HLY weighting function W(r) over space:',f14.4,' Bohr^3')") tot_wsum
!write(*,"(' Generating HLY grid points took up wall clock time:',i6,' s')") iwt2-iwt1

contains
	!Evaluate cached radial atomic density (built-in Lagrangian table or Table 1 multi-exponential) at r_bohr
	real*8 function hly_atmdens(iel,r_bohr)
	integer,intent(in) :: iel
	real*8,intent(in) :: r_bohr
	real*8 :: d1_tmp,d2_tmp
	integer :: icomp
	hly_atmdens=0D0
	if (iel<=0.or.iel>nelesupp) return
	if (r_bohr>=ele_rcut(iel)) return
	if (use_tab1(iel)==1) then
		do icomp=1,t1_N(iel)
			hly_atmdens=hly_atmdens+t1_A(icomp,iel)*dexp(-t1_B(icomp,iel)*r_bohr)
		end do
	else if (npttab(iel)>0) then
		call lagintpol(atmradpos(1:npttab(iel)),rhotab(1:npttab(iel),iel),npttab(iel),r_bohr,hly_atmdens,d1_tmp,d2_tmp,1)
		if (hly_atmdens<0D0) hly_atmdens=0D0
	end if
	end function

	subroutine hly_grow_buf(crd_arr,wei_arr,ncap,ncur)
	real*8,allocatable,intent(inout) :: crd_arr(:,:),wei_arr(:)
	integer,intent(inout) :: ncap
	integer,intent(in) :: ncur
	real*8,allocatable :: tmp_c(:,:),tmp_w(:)
	integer :: newcap
	newcap=ncap*2
	allocate(tmp_c(3,newcap),tmp_w(newcap))
	tmp_c(:,1:ncur)=crd_arr(:,1:ncur)
	tmp_w(1:ncur)=wei_arr(1:ncur)
	call move_alloc(tmp_c,crd_arr)
	call move_alloc(tmp_w,wei_arr)
	ncap=newcap
	end subroutine
end subroutine



!!------- Fast chunked BLAS assembly of the ESP least-squares normal matrix A and RHS vector B
! Accumulates (with scale factor scale_fac, e.g. 1.0 or conformer weight):
!   Asub(i,j) += scale_fac * sum_{p=1}^{npt} w_p / (r_{pi} * r_{pj})
!   Bsub(i)   += scale_fac * sum_{p=1}^{npt} w_p * V_QM(p) / r_{pi}
! where w_p = ptwei(p) when iusewei==1 (e.g., HLY quadrature weights), or w_p = 1.0 when iusewei==0 (MK/CHELPG).
! Uses OpenMP + BLAS-3 DSYRK / BLAS-2 DGEMV in memory-bounded point chunks so assembly stays fast even for
! 100k+ points and hundreds of fitting centers. Shared by fitESP and RESPiter.
subroutine build_ESP_linmat(nfitcen,fitcen,npt,pts,vqm,iusewei,nweipt,ptwei,scale_fac,Asub,Bsub)
use defvar
implicit real*8 (a-h,o-z)
integer,intent(in) :: nfitcen,npt,iusewei,nweipt
real*8,intent(in) :: fitcen(3,nfitcen),pts(3,npt),vqm(npt),ptwei(nweipt),scale_fac
real*8,intent(inout) :: Asub(nfitcen,nfitcen),Bsub(nfitcen)
real*8,allocatable :: Mblk(:,:),vblk(:)
integer :: nblk,ibeg,iend,m,k,ipt,icen,jcen
real*8 :: sw,px,py,pz,ddx,ddy,ddz,dis

if (npt<=0.or.nfitcen<=0) return
!Keep temporary chunk matrix <= ~16 MB regardless of system size
nblk=min(4096,max(256,2000000/max(1,nfitcen)))
nblk=min(nblk,npt)
allocate(Mblk(nblk,nfitcen),vblk(nblk))

do ibeg=1,npt,nblk
	iend=min(npt,ibeg+nblk-1)
	m=iend-ibeg+1
	!$OMP parallel do default(none) &
	!$OMP shared(ibeg,m,nfitcen,pts,fitcen,vqm,iusewei,ptwei,scale_fac,Mblk,vblk) &
	!$OMP private(k,ipt,icen,sw,px,py,pz,ddx,ddy,ddz,dis) num_threads(nthreads)
	do k=1,m
		ipt=ibeg+k-1
		if (iusewei==1) then
			sw=dsqrt(max(0D0,ptwei(ipt)*scale_fac))
		else
			sw=dsqrt(max(0D0,scale_fac))
		end if
		vblk(k)=sw*vqm(ipt)
		px=pts(1,ipt); py=pts(2,ipt); pz=pts(3,ipt)
		do icen=1,nfitcen
			ddx=px-fitcen(1,icen)
			ddy=py-fitcen(2,icen)
			ddz=pz-fitcen(3,icen)
			dis=dsqrt(ddx*ddx+ddy*ddy+ddz*ddz)
			if (dis>1D-12) then
				Mblk(k,icen)=sw/dis
			else
				Mblk(k,icen)=0D0
			end if
		end do
	end do
	!$OMP end parallel do
	!Asub(upper) += Mblk^T * Mblk,  Bsub += Mblk^T * vblk
	call dsyrk('U','T',nfitcen,m,1D0,Mblk,nblk,1D0,Asub,nfitcen)
	call dgemv('T',m,nfitcen,1D0,Mblk,nblk,vblk,1,1D0,Bsub,1)
end do

!Symmetrize lower triangle from updated upper triangle
do icen=1,nfitcen
	do jcen=icen+1,nfitcen
		Asub(jcen,icen)=Asub(icen,jcen)
	end do
end do
deallocate(Mblk,vblk)
end subroutine


!!---- Return index of (real) atom that closest to a point
subroutine pointcloseatom(x,y,z,iclose)
use defvar
implicit real*8 (a-h,o-z)
real*8 x,y,z
integer iclose
dist2min=1E10
do iatm=1,ncenter
    if (a(iatm)%index<1) cycle
    dist2=(x-a(iatm)%x)**2+(y-a(iatm)%y)**2+(z-a(iatm)%z)**2
    if (dist2<dist2min) then
        iclose=iatm
        dist2min=dist2
    end if
end do
end subroutine



!!------ Set vdW radius and check sanity and complete vdW radius table for all involved elements
!iradtype=-1: Load radii from external file
!iradtype=0: Use UFF radii scaled by 1/1.2
!iradtype=1: Use radius specific for MK
!iradtype=2: Use radius specific for CHELPG
!espfitvdwr is in Bohr
subroutine setESPfitvdwr(iradtype,espfitvdwr)
use defvar
use util
implicit real*8 (a-h,o-z)
integer iradtype
real*8 espfitvdwr(nelesupp)
character c80*80,c200tmp*200

if (iradtype>0) then
	if (iradtype==1) then !For MK, copied from GetvdW routine (utilam)
		espfitvdwr(1:17)=(/1.20d0,1.20d0,&
		1.37d0,1.45d0,1.45d0,1.50d0,1.50d0,1.40d0,1.35d0,1.30d0,&
		! 1.57d0,1.36d0,1.24d0,1.17d0,1.80d0,1.75d0,1.70d0/) !From Gaussian code
		1.57d0,1.65d0,1.65d0,1.8d0,1.80d0,1.75d0,1.70d0/) !Modified according to my chemical intuition with consulting Bondi and UFF radii
		espfitvdwr(1:17)=espfitvdwr(1:17)/b2a !to Bohr
	else if (iradtype==2) then !For CHELPG
		espfitvdwr(1:2)=1.45D0 !vdW radius copied from GetvdW routine (utilam), some of them are given in CHELPG original paper
		espfitvdwr(3:6)=1.5D0
		espfitvdwr(7:10)=1.7D0
		espfitvdwr(11:18)=2D0
		espfitvdwr(1:18)=espfitvdwr(1:18)/b2a !to Bohr
	end if
	write(*,*) "Atomic radii used:"
	do ielem=1,nelesupp
		if (any(a%index==ielem).and.espfitvdwr(ielem)/=-1D0) write(*,"(' Element:',a,'     vdW radius (Angstrom):',f6.3)") ind2name(ielem),espfitvdwr(ielem)*b2a
	end do
	do iatm=1,ncenter
		idxtmp=a(iatm)%index
		if (espfitvdwr(idxtmp)==-1D0) then
			if (ispecial==0) then
				write(*,"(/,' vdW radius used in fitting for ',a,' is missing, input it in Angstrom, e.g. 1.7')") ind2name(idxtmp)
				write(*,"(a)") " Hint: If pressing ENTER button directly, corresponding UFF radii scaled by 1/1.2 will be used, &
                &which usually is a proper workaround. (If you want to automatically employ this treatment, setting ""ispecial"" in settings.ini to 1)"
				read(*,"(a)") c80
				if (c80==" ") then
					espfitvdwr(idxtmp)=vdwr_UFF(idxtmp)/1.2D0
					write(*,"(' Radius of ',a,' has been set to',f8.4,' Angstrom')") ind2name(idxtmp),espfitvdwr(idxtmp)*b2a
				else
					read(c80,*) tmpval
					espfitvdwr(idxtmp)=tmpval/b2a
				end if
            else if (ispecial==1) then
                espfitvdwr(idxtmp)=vdwr_UFF(idxtmp)/1.2D0
				write(*,"(/,' NOTE: vdW radius used in fitting for ',a,' is missing!')") ind2name(idxtmp)
				write(*,"(a,f6.3,a)") " Because ""ispecial"" parameter has been set to 1, therefore UFF radii of this element scaled by &
                &1/1.2 (",espfitvdwr(idxtmp)*b2a," Angstrom) is directly used, which usually is a proper workaround"
            end if
		end if
	end do
	
else if (iradtype==0) then !UFF radii
	do iatm=1,ncenter
		idxtmp=a(iatm)%index
		if (espfitvdwr(idxtmp)==-1D0) then
			espfitvdwr(idxtmp)=vdwr_UFF(idxtmp)/1.2D0
			write(*,"(' Radius of ',a,' has been set to',f8.4,' Angstrom')") ind2name(idxtmp),espfitvdwr(idxtmp)*b2a
		end if
	end do

else if (iradtype==-1) then !From external file
2737	write(*,*) "Input the path of the file containing element radii, e.g. C:\elerad.txt"
	do while(.true.)
		read(*,"(a)") c200tmp
		inquire(file=c200tmp,exist=alive)
		if (alive) exit
		write(*,*) "Cannot find the file, input again"
	end do
	open(10,file=c200tmp,status="old")
	do iatm=1,ncenter
		idxtmp=a(iatm)%index
		if (espfitvdwr(idxtmp)==-1D0) then
			call loclabel(10,ind2name(idxtmp),ifound)
			if (ifound==1) then
				read(10,*) c80,espfitvdwr(idxtmp)
				espfitvdwr(idxtmp)=espfitvdwr(idxtmp)/b2a
				write(*,"(' Radius of ',a,' has been set to',f8.4,' Angstrom')") ind2name(idxtmp),espfitvdwr(idxtmp)*b2a
			else
				write(*,"(' Error: Unable to find radius of element ',a,'!')") ind2name(idxtmp)
				close(10)
				goto 2737
			end if
		end if
	end do
	close(10)
end if
end subroutine


!!-------- Load the number of ESP fitting centers and fitting points from Gaussian pop=MK/CHELPG
subroutine loadgauESP_num(gauoutfilepath,nfitcen,nESPpt)
use util
character c80*80,gauoutfilepath*200
open(10,file=gauoutfilepath,status="old")
call loclabel(10,"NAtoms")
read(10,*) c80,nfitcen
call loclabel(10,"points will be used for")
read(10,*) nESPpt
write(*,"(' Total number of fitting points used:',i10)") nESPpt
close(10)
end subroutine
!!-------- Load ESP fitting centers, fitting points with ESP values from Gaussian pop=MK/CHELPG with IOp(6/33=2) output file
! Using these data, the result will be exactly identical to those outputted by Gaussian
! Note: For Gaussian pop=MK task, even if IOp(6/42=6) has been specified to make the density of fitting point identical to the default value of Multiwfn,
! the result of Multiwfn and Gaussian is different, because after my careful visual comparison, I found that Gaussian automatically eliminate fitting points
! in highly aggregated region. While for single atom, the number of fitting points used by Gaussian and Multiwfn are completely identical.
subroutine loadgauESP(gauoutfilepath,nfitcen,fitcen,nESPpt,ESPpt,ESPptval)
use util
use defvar
implicit real*8 (a-h,o-z)
character gauoutfilepath*200
real*8 fitcen(3,nfitcen),ESPpt(3,nESPpt),ESPptval(nESPpt)
open(10,file=gauoutfilepath,status="old")
call loclabel(10,"Atomic Center    1 is at")
do icen=1,nfitcen
	read(10,"(32x,3f10.6)") fitcen(:,icen)
end do
fitcen=fitcen/b2a
call loclabel(10,"ESP Fit Center",ifound,0)
do ipt=1,nESPpt
	read(10,"(32x,3f10.6)") ESPpt(:,ipt)
end do
ESPpt=ESPpt/b2a
call loclabel(10," Fit ",ifound,0)
do ipt=1,nESPpt
	read(10,"(14x,f10.6)") ESPptval(ipt)
end do
close(10)
end subroutine

!!---------- Calculating ESP at fitting points during calculation of ESP fitting charges
!iESPtype=1: Take nuclear charge into account  /=1: Ignore nuclear contribution
!ishowprompt=1: Show prompts  =0: Do not show
subroutine fitESP_calcESP(ishowprompt,iESPtype,nESPpt,ESPpt,ESPptval,calcfilepath)
use defvar
use functions
use util
implicit real*8 (a-h,o-z)
integer ishowprompt,nESPpt,iESPtype
real*8 ESPpt(3,nESPpt),ESPptval(nESPpt)
character c400tmp*400,filename_tmp*200
character(len=*) calcfilepath

call walltime(iwalltime1)
if (ishowprompt==1) write(*,*) "Calculating ESP at fitting points, please wait..."
!If possible, use cubegen to calculate ESP to reduce computational time
alive=.false.
if (cubegenpath/=" ".and.ifiletype==1) then
	inquire(file=cubegenpath,exist=alive)
	if ((.not.alive.and.cubegenpath/="none").and.ishowprompt==1) then
		write(*,"(a)") " Note: Albeit current file type is fch/fchk/chk and ""cubegenpath"" parameter in settings.ini has been defined, &
		&the cubegen cannot be found, therefore electrostatic potential will still be calculated using internal code of Multiwfn"
	end if
end if

if (alive.and.ifiletype==1) then !Use cubegen to calculate ESP
	if (ishowprompt==1) write(*,"(a)") " Since the input file type is fch/fchk/chk and ""cubegenpath"" parameter in settings.ini has been properly defined, &
	&now Multiwfn directly invokes cubegen to calculate electrostatic potential"
	
	!Generate cubegen input file
	open(10,file="cubegenpt.txt",status="replace")
	do ipt=1,nESPpt
		write(10,"(3f16.8)") ESPpt(:,ipt)*b2a
	end do
	close(10)
	ncubegenthreads=1 !Parallel implementation prior to G16 is buggy, so test here
	if (index(cubegenpath,"G16")/=0.or.index(cubegenpath,"g16")/=0) ncubegenthreads=nthreads
    
	filename_tmp=calcfilepath
	if (index(filename,".chk")/=0) call chk2fch(filename_tmp)
	write(c400tmp,"(a,i5,a)") """"//trim(cubegenpath)//"""",ncubegenthreads," potential="//trim(cubegendenstype)//" "//&
	""""//trim(filename_tmp)//""""//" ESPresult.cub -5 h < cubegenpt.txt > nouseout"
    call runcommand(c400tmp)
	if (index(filename,".chk")/=0) call delfile(filename_tmp)
	
	!Load ESP data from cubegen resulting file
	open(10,file="ESPresult.cub",status="old")
	do iskip=1,6+ncenter
		read(10,*)
	end do
	do ipt=1,nESPpt
		read(10,*) xtmp,ytmp,ztmp,ESPptval(ipt)
		if (iESPtype==2.or.iESPtype==3) ESPptval(ipt)=ESPptval(ipt)-nucesp(xtmp/b2a,ytmp/b2a,ztmp/b2a) !Remove nuclear contribution
	end do
	close(10)
    
	!Delete intermediate files
    call delfile("cubegenpt.txt ESPresult.cub nouseout")
    
else !Use internal code to evaluate ESP
    nESPthreads=nthreads
    if (iESPcode==2.or.iESPcode==3) then
        call doinitlibreta(1)
        if (isys==1.and.nESPthreads>12) nESPthreads=12
    end if
    write(*,*)
    ifinish=0;ishowprog=1
    call showprog(0,nESPpt)
    ntmp=floor(nESPpt/100D0)
	!$OMP PARALLEL DO SHARED(ifinish,ESPptval,ishowprog) PRIVATE(ipt) schedule(dynamic) NUM_THREADS(nESPthreads)
	do ipt=1,nESPpt
		if (iESPtype==1) then !Take nuclear charge into account
			ESPptval(ipt)=totesp(ESPpt(1,ipt),ESPpt(2,ipt),ESPpt(3,ipt))
		else if (iESPtype==2.or.iESPtype==3) then !Do not take nuclear charge into account
			ESPptval(ipt)=eleesp(ESPpt(1,ipt),ESPpt(2,ipt),ESPpt(3,ipt))
		end if
		if (ntmp/=0) then
			!$OMP CRITICAL
			ifinish=ifinish+1
			ishowprog=mod(ifinish,ntmp)
			if (ishowprog==0) call showprog(floor(100D0*ifinish/nESPpt),100)
			!$OMP END CRITICAL
        end if
	end do
    !$OMP END PARALLEL DO
    if (ishowprog/=0) call showprog(100,100)
end if
call walltime(iwalltime2)
if (ishowprompt==1) write(*,"(' Calculation of ESP took up wall clock time',i10,' s')") iwalltime2-iwalltime1
end subroutine

!!--------- Generate numpt points scattered evenly on an unit sphere, used by e.g. module of obtaining MK charge
! Input argument numpt is the expected number of points, while the return value is actual number
! ptcrd store coordinates of the points 
subroutine unitspherept(ptcrd,numpt)
implicit real*8 (a-h,o-z)
real*8 ptcrd(3,numpt)
integer numpt
pi=3.141592653589793D0
!The average number of equator points in all XY layes is numequ*2/pi, and there are numvert=numequ/2 layers
!Solve (numequ*2/pi)*numequ/2=numpt one can get numequ=sqrt(numpt*pi)
numequ=int(sqrt(numpt*pi)) !Maximal number of point in each XY layer
numvert=numequ/2
ipt=0
do ivert=0,numvert
	angz=dfloat(ivert)/numvert*pi
	scalexy=sin(angz)
	z=cos(angz)
	numxy=int(numequ*scalexy)
	if (numxy==0) numxy=1
	do ihori=1,numxy
		ipt=ipt+1
		if (ipt>numpt) then
			numpt=ipt-1
			return
		end if
		angxy=2D0*pi*ihori/numxy
		ptcrd(1,ipt)=cos(angxy)*scalexy
		ptcrd(2,ipt)=sin(angxy)*scalexy
		ptcrd(3,ipt)=z
	end do
end do
numpt=ipt
end subroutine



!!------- Output all calculated charges (including additional fitting centers) to a .chg file
!ifileid is the file id that can be used in this routine
subroutine outallchg(ifileid,charge,fitcen,nfitcen)
use defvar
use util
integer ifileid,i,nfitcen
real*8 charge(nfitcen),fitcen(3,nfitcen)
character selectyn,chgfilename*200
call path2filename(firstfilename,chgfilename)
write(*,"(a)") " If outputting coordinates of all fitting centers with their charges to "//trim(chgfilename)//".chg in current folder? (y/n)"
read(*,*) selectyn
if (selectyn=="y".or.selectyn=="Y") then
	open(ifileid,file=trim(chgfilename)//".chg",status="replace")
    do icen=1,nfitcen
		if (icen<=ncenter) then
			write(10,"(a,3f12.6,f15.10)") a(icen)%name,fitcen(:,icen)*b2a,charge(icen)
		else
			write(10,"(a,3f12.6,f15.10)") "X ",fitcen(:,icen)*b2a,charge(icen)
		end if
	end do
	close(ifileid)
	write(*,"(a)") " Result have been saved to "//trim(chgfilename)//".chg in current folder"
	write(*,"(a)") " Columns 1 to 5 are name,X,Y,Z,charge respectively, unit is Angstrom"
    write(*,*) "X correspond to additional fitting centers"
end if
end subroutine



!!--------- Calculate REPEAT (Repeating Electrostatic Potential Extracted ATomic) charges ---------
subroutine REPEAT
use defvar
use util
implicit none

integer,parameter :: maxslabreg=20,maxchgcons=500,maxeqvgrp=1000
real*8 :: qtot,rmin_scale,rmax_scale,pot_scale
real*8 :: qeq_a,qeq_w,harm_strength,harm_target,hyper_a,hyper_b,resp_conv
real*8 :: cellv(3,3),orgvec(3),Hinv(3,3),hperp(3),vol,detH,v_nuc_avg,v_all_avg
real*8 :: rvdw_bohr(0:nelesupp),rmin_atm(ncenter),rmax_atm(ncenter),xyz_bohr(3,ncenter)
real*8 :: alpha_ew,rcut_ew,kcut_ew,mean_qm,delta_phi,rmse,rrms_raw,rrms_cen,max_err
real*8 :: slab_rmin(maxslabreg),slab_rmax(maxslabreg),slab_len(maxslabreg)
real*8 :: chgconsval(maxchgcons),t1,t2,dV_eff,rest_scale
integer :: stride(3),slab_dir(maxslabreg),slab_natm(maxslabreg),nx_s,ny_s,nz_s
integer :: isampmode,iradtype,iresttype,iqeq_wmode,iharm_scope,max_resp_iter
integer :: ieqvcons,ichgcons,ioutfitpt,ipot_sign,ipot_unit,isign_auto
integer :: nslab,nslab_sel,nfitpt,nws,nL,nk,ierr,isel,isel2,ides,i,j,iatm,iele,ndata
integer :: s1,s2,s3,nwall1,nwall2,nchgcons,neqvlist,niter_used,idx,ieqv,icons,isep,iopp_dir
integer :: nparm_qeq(nelesupp)
real*8 :: chiparm_qeq(nelesupp),Jparm_qeq(nelesupp),Rparm_qeq(nelesupp)
real*8 :: qmin_qeq(nelesupp),qmax_qeq(nelesupp)
integer,allocatable :: slab_atms(:,:)
integer,allocatable :: eqvlist(:,:),eqvlistlen(:),chgconsatm(:,:),chgconsnatm(:)
integer,allocatable :: iatmtmp(:),atom_mapped(:),elem2cls(:)
real*8,allocatable :: ws_shifts(:,:),Lvec(:,:),klist(:,:),wk(:)
real*8,allocatable :: fit_xyz(:,:),fit_qm(:),fit_pot(:),A_base(:,:),B_base(:),mean_phi(:),atmchg(:)
logical :: is_ortho,use_rmax,has_cust_rad,has_opp
character(len=200) :: custradfile,eqvconsfile,chgconsfile,c200tmp
character(len=80) :: c80tmp
character(len=2000) :: c2000tmp
character(len=2),parameter :: dirlabel(6)=(/ "+X","-X","+Y","-Y","+Z","-Z" /)
character(len=2) :: cdir

interface
    subroutine repeat_build_ws_shifts(cellv,Hinv,hperp,is_ortho,ws_shifts,nws)
        real*8,intent(in) :: cellv(3,3),Hinv(3,3),hperp(3)
        logical,intent(in) :: is_ortho
        real*8,allocatable,intent(out) :: ws_shifts(:,:)
        integer,intent(out) :: nws
    end subroutine
    subroutine repeat_setup_ewald(cellv,&
        Hinv,hperp,vol,detH,is_ortho,alpha,rcut,kcut,Lvec,nL,klist,wk,nk,ierr)
        real*8,intent(in) :: cellv(3,3)
        real*8,intent(out) :: Hinv(3,3),hperp(3),vol,detH,alpha,rcut,kcut
        logical,intent(out) :: is_ortho
        real*8,allocatable,intent(out) :: Lvec(:,:),klist(:,:),wk(:)
        integer,intent(out) :: nL,nk,ierr
    end subroutine
    subroutine repeat_select_points(natm,xyz_bohr,cellv,Hinv,orgvec,stride,&
        isampmode,rmin_atm,rmax_atm,use_rmax,&
        nslab,maxslabreg,slab_natm,slab_atms,slab_dir,slab_rmin,slab_rmax,slab_len,&
        ws_shifts,nws,pot_scale,nfitpt,fit_xyz,fit_qm)
        integer,intent(in) :: natm,stride(3),isampmode,nslab,maxslabreg,nws
        integer,intent(in) :: slab_natm(maxslabreg),slab_atms(natm,maxslabreg),slab_dir(maxslabreg)
        real*8,intent(in) :: xyz_bohr(3,natm),cellv(3,3),Hinv(3,3),orgvec(3)
        real*8,intent(in) :: rmin_atm(natm),rmax_atm(natm),pot_scale
        real*8,intent(in) :: slab_rmin(maxslabreg),slab_rmax(maxslabreg),slab_len(maxslabreg)
        real*8,intent(in) :: ws_shifts(3,nws)
        logical,intent(in) :: use_rmax
        integer,intent(out) :: nfitpt
        real*8,allocatable,intent(out) :: fit_xyz(:,:),fit_qm(:)
    end subroutine
end interface

if (.not.allocated(cubmat)) then
    write(*,*)
    write(*,"(a)") " Error: Grid data of electrostatic/Hartree potential is not loaded in memory!"
    write(*,"(a)") " To calculate REPEAT charges, please load a CP2K Hartree potential cube file (*-v_hartree-*.cube) &
    &or a VASP LOCPOT file (generated with LVHAR=.TRUE.) as input file."
    write(*,*) "Press ENTER button to return"
    read(*,*)
    return
end if
if (ncenter<1) then
    write(*,*) "Error: No atoms are present in the loaded file!"
    write(*,*) "Press ENTER button to return"
    read(*,*)
    return
end if

write(*,*)
write(*,"(a)") " Citation of REPEAT method: J. Chem. Theory Comput., 5, 2866-2878 (2009)"
write(*,"(a)") " Citation of CP2K periodic RESP/REPEAT: Phys. Chem. Chem. Phys., 17, 14307-14316 (2015)"
write(*,"(a)") " Note: For CP2K, load *-v_hartree-*.cube. For VASP, load LOCPOT generated with LVHAR=.TRUE."

!Ensure periodic cell vectors match the grid vectors
if (ifPBC/=3) then
    call grid2cellinfo
    write(*,"(a)") " Note: Periodic cell vectors have been automatically set from the loaded grid box (cellv = ngrid * gridv)."
end if
cellv(:,1)=gridv1(:)*dble(nx)
cellv(:,2)=gridv2(:)*dble(ny)
cellv(:,3)=gridv3(:)*dble(nz)
orgvec=(/ orgx,orgy,orgz /)

do iatm=1,ncenter
    xyz_bohr(1,iatm)=a(iatm)%x
    xyz_bohr(2,iatm)=a(iatm)%y
    xyz_bohr(3,iatm)=a(iatm)%z
end do

!Auto-detect potential sign directly from grid values near atomic nuclei vs global average
call repeat_detect_pot_sign(ncenter,xyz_bohr,cellv,orgvec,isign_auto,v_nuc_avg,v_all_avg,ierr)
if (ierr/=0) then
    write(*,*) "Error: Degenerate or invalid periodic grid/cell vectors!"
    write(*,*) "Press ENTER button to return"
    read(*,*)
    return
end if

ipot_sign=isign_auto
ipot_unit=0 !Assume atomic units (Hartree); VASP LOCPOT users should convert eV to a.u. on load (or set eV in option 10)

write(*,*)
if (ipot_sign==-1) then
    write(*,"(a)") " Auto-detected potential sign: Electron potential energy (-ESP)"
else
    write(*,"(a)") " Auto-detected potential sign: Electrostatic potential (+ESP)"
end if
write(*,"(a)") " Assumed potential unit: a.u. (Hartree) (Can be changed in option 10 if needed)"
if (index(firstfilename,"LOCPOT")/=0) then
    write(*,"(a)") " Note for VASP LOCPOT: Ensure you converted LOCPOT from eV to a.u. when loading it &
    &(otherwise select eV in option 10). Sign (+ESP vs -ESP) is automatically detected."
end if

!Initialize default parameters (Sphere/Cambridge/Rmin=1.3/Rmax=2.3 defaults, with dynamic stride)
qtot=0D0
isampmode=1        !1=Sphere sampling, 2=Slab sampling
iradtype=1         !1=Cambridge, 2=UFF, 3=Bondi, 4=Custom
rmin_scale=1.3D0
rmax_scale=2.3D0   !<=0 disables outer cutoff (Campana 2009)
call repeat_auto_stride(stride)
iresttype=0        !0=None, 1=Campana QEq, 2=Harmonic, 3=Hyperbolic RESP
iqeq_wmode=1       !1=w_j=2*a/J_j^00 (Campana Table 2), 2=uniform w
qeq_a=0.005D0
qeq_w=0.001D0
harm_strength=0.001D0
harm_target=0D0
iharm_scope=1      !1=heavy atoms (Z>1), 2=all atoms
hyper_a=0.0005D0
hyper_b=0.1D0
max_resp_iter=50
resp_conv=1D-6
ieqvcons=0         !0=None, 1=From file, 2=Interactive, 3=Same element equivalent
ichgcons=0         !0=None, 1=From file, 2=Interactive
ioutfitpt=0
custradfile=" "
eqvconsfile=" "
chgconsfile=" "
has_cust_rad=.false.

!Default slab sampling region
allocate(slab_atms(ncenter,maxslabreg))
nslab=1
slab_natm=0
slab_natm(1)=ncenter
do iatm=1,ncenter
    slab_atms(iatm,1)=iatm
end do
slab_dir(1)=5       !+Z
slab_rmin(1)=2.5D0  !Angstrom
slab_rmax(1)=4.5D0  !Angstrom
slab_len(1)=3.0D0   !Angstrom

allocate(eqvlist(ncenter,ncenter),eqvlistlen(ncenter))
allocate(chgconsatm(ncenter,maxchgcons),chgconsnatm(maxchgcons))
neqvlist=ncenter
do iatm=1,ncenter
    eqvlistlen(iatm)=1
    eqvlist(1,iatm)=iatm
end do
nchgcons=0
chgconsnatm=0
chgconsval=0D0

REPEATcyc: do while(.true.)
    write(*,*)
    call menutitle("REPEAT atomic charge",13,1)
    write(*,*) "-1 Choose preset of REPEAT fitting setting (Multiwfn, CP2K, or Campana 2009)"
    write(*,*) " 0 Return"
    write(*,*) " 1 Start REPEAT calculation!"
    write(*,"(a,f10.4)") "  2 Set net charge of periodic cell, current:",qtot
    if (isampmode==1) then
        write(*,*) " 3 Choose distribution of fitting points, current: Sphere sampling"
        if (iradtype==1) write(*,*) " 4 Choose vdW radii table, current: Cambridge"
        if (iradtype==2) write(*,*) " 4 Choose vdW radii table, current: UFF"
        if (iradtype==3) write(*,*) " 4 Choose vdW radii table, current: Bondi"
        if (iradtype==4) write(*,*) " 4 Choose vdW radii table, current: Customized"
        if (rmax_scale>0D0) then
            write(*,"(a,f6.3,a,f6.3,a)") "  5 Set R_min and R_max scale factors, current: R_min=",rmin_scale,&
            "*R_vdW, R_max=",rmax_scale,"*R_vdW"
        else
            write(*,"(a,f6.3,a)") "  5 Set R_min and R_max scale factors, current: R_min=",rmin_scale,&
            "*R_vdW, R_max= Unlimited"
        end if
    else
        write(*,*) " 3 Choose distribution of fitting points, current: Slab sampling"
        write(*,"(a,i3)") "  4 Configure slab sampling regions, current number of regions:",nslab
    end if
    write(*,"(a,3i4)") "  6 Set grid sampling stride in X,Y,Z, current:",stride(1),stride(2),stride(3)
    if (iresttype==0) then
        write(*,*) " 7 Set charge restraint, current: None"
    else if (iresttype==1) then
        if (iqeq_wmode==1) then
            write(*,"(a,f8.5,a)") "  7 Set charge restraint, current: Campana QEq (a=",qeq_a,", w_j=2a/J_j^00)"
        else
            write(*,"(a,f9.6,a)") "  7 Set charge restraint, current: Campana QEq (uniform w=",qeq_w," a.u.)"
        end if
    else if (iresttype==2) then
        if (iharm_scope==1) then
            write(*,"(a,es10.3,a,f6.3,a)") "  7 Set charge restraint, current: Harmonic (heavy atoms, k=",&
            harm_strength,", q0=",harm_target,")"
        else
            write(*,"(a,es10.3,a,f6.3,a)") "  7 Set charge restraint, current: Harmonic (all atoms, k=",&
            harm_strength,", q0=",harm_target,")"
        end if
    else if (iresttype==3) then
        write(*,"(a,f8.5,a,f7.4,a)") "  7 Set charge restraint, current: Hyperbolic RESP (a=",hyper_a,", b=",hyper_b,")"
    end if
    if (ieqvcons==0) write(*,*) " 8 Set atom equivalence constraints, current: None"
    if (ieqvcons==1) write(*,"(a)") "  8 Set atom equivalence constraints, current: From file ("//trim(eqvconsfile)//")"
    if (ieqvcons==2) write(*,"(a,i5,a)") "  8 Set atom equivalence constraints, current: Interactive (",neqvlist," unique groups)"
    if (ieqvcons==3) write(*,*) " 8 Set atom equivalence constraints, current: Equivalent by chemical element"
    if (ichgcons==0) write(*,*) " 9 Set fragment charge constraints, current: None"
    if (ichgcons==1) write(*,"(a)") "  9 Set fragment charge constraints, current: From file ("//trim(chgconsfile)//")"
    if (ichgcons==2) write(*,"(a,i4,a)") "  9 Set fragment charge constraints, current: Interactive (",nchgcons," constraints)"
    if (ipot_sign==-1.and.ipot_unit==0) then
        write(*,"(a)") " 10 Set potential sign and unit, current: Electron potential (-ESP), a.u."
    else if (ipot_sign==-1.and.ipot_unit==1) then
        write(*,"(a)") " 10 Set potential sign and unit, current: Electron potential (-ESP), eV"
    else if (ipot_sign== 1.and.ipot_unit==0) then
        write(*,"(a)") " 10 Set potential sign and unit, current: Electrostatic potential (+ESP), a.u."
    else if (ipot_sign== 1.and.ipot_unit==1) then
        write(*,"(a)") " 10 Set potential sign and unit, current: Electrostatic potential (+ESP), eV"
    end if
    if (ioutfitpt==0) write(*,"(a)") " 11 Toggle exporting fitting points / fitted ESP after calculation, current: No"
    if (ioutfitpt==1) write(*,"(a)") " 11 Toggle exporting fitting points / fitted ESP after calculation, current: Yes"
    read(*,*) isel

    if (isel==0) then
        exit REPEATcyc
    else if (isel==-1) then
        write(*,*) "Select parameter preset:"
        write(*,"(a)") " 1 Multiwfn default (Sphere, Cambridge vdW, Rmin=1.3, Rmax=2.3, auto stride, unrestrained)"
        write(*,"(a)") " 2 CP2K style REPEAT (Sphere, Cambridge vdW, Rmin=1.0, Rmax=2.0, stride=2 2 2, unrestrained)"
        write(*,"(a)") " 3 Original Campana 2009 REPEAT (Sphere, UFF vdW, Rmin=1.0, Rmax=unlimited, stride=1 1 1, unrestrained)"
        read(*,*) isel2
        if (isel2==1) then
            isampmode=1; iradtype=1; rmin_scale=1.3D0; rmax_scale=2.3D0; iresttype=0
            call repeat_auto_stride(stride)
            write(*,*) "Applied Multiwfn default REPEAT preset"
        else if (isel2==2) then
            isampmode=1; iradtype=1; rmin_scale=1.0D0; rmax_scale=2.0D0; stride=(/ 2,2,2 /); iresttype=0
            write(*,*) "Applied CP2K style REPEAT preset"
        else if (isel2==3) then
            isampmode=1; iradtype=2; rmin_scale=1.0D0; rmax_scale=0.0D0; stride=(/ 1,1,1 /); iresttype=0
            write(*,*) "Applied Campana 2009 REPEAT preset"
        end if
    else if (isel==2) then
        write(*,*) "Input net charge of the periodic cell, e.g. 0 or -1"
        read(*,*) qtot
    else if (isel==3) then
        write(*,*) "Select sampling mode of fitting points:"
        write(*,*) "1 Sphere sampling (exclude inside R_min, optionally bound within R_max)"
        write(*,"(a)") " 2 Slab sampling (rectangular boxes above/below surface atoms)"
        read(*,*) isel2
        if (isel2==1.or.isel2==2) isampmode=isel2
    else if (isel==4.and.isampmode==1) then
        write(*,*) "Select van der Waals radii table:"
        write(*,"(a)") " 1 Cambridge Structural Database (Bondi + Rowland/Taylor + Mantina + scaled metallic)"
        write(*,*) "2 UFF (Rappe et al. 1992, used in original REPEAT paper)"
        write(*,*) "3 Bondi (Multiwfn built-in Bondi vdW radii)"
        write(*,"(a)") " 4 Customized (load from external plain text file, e.g. 'B 1.92' per line in Angstrom)"
        read(*,*) isel2
        if (isel2>=1.and.isel2<=3) then
            iradtype=isel2
        else if (isel2==4) then
            write(*,"(a)") " Input path of file containing element radii in Angstrom (format: 'Element Radius' per line):"
            do while(.true.)
                read(*,"(a)") custradfile
                inquire(file=custradfile,exist=alive)
                if (alive) exit
                write(*,*) "Error: Cannot find the file, input again"
            end do
            iradtype=4
            has_cust_rad=.true.
        end if
    else if (isel==4.and.isampmode==2) then
        do while(.true.)
            write(*,*)
            write(*,*) "Current slab sampling regions:"
            if (nslab==0) then
                write(*,*) "  (None)"
            else
                do i=1,nslab
                    write(*,"('  Region',i3,':  Dir=',a2,'  RANGE=[',f6.2,',',f6.2,'] Ang  LENGTH=',f6.2,' Ang  Natoms=',i5)") &
                    i,dirlabel(slab_dir(i)),slab_rmin(i),slab_rmax(i),slab_len(i),slab_natm(i)
                end do
            end if
            write(*,*) "0 Finish configuring slab regions"
            write(*,*) "1 Add a new slab sampling region"
            write(*,*) "2 Clear all slab regions and redefine"
            write(*,*) "3 Add opposite-direction counterpart of the last region (e.g. +Z <-> -Z)"
            read(*,*) isel2
            if (isel2==0) then
                exit
            else if (isel2==2) then
                nslab=0
            else if (isel2==3) then
                if (nslab<=0) then
                    write(*,*) "Error: No existing slab region to mirror!"
                    cycle
                end if
                if (nslab>=maxslabreg) then
                    write(*,*) "Error: Maximum number of slab regions reached!"
                    cycle
                end if
                if (mod(slab_dir(nslab),2)==1) then
                    iopp_dir=slab_dir(nslab)+1
                else
                    iopp_dir=slab_dir(nslab)-1
                end if
                has_opp=.false.
                do j=1,nslab
                    if (slab_dir(j)==iopp_dir.and.slab_natm(j)==slab_natm(nslab).and.&
                        abs(slab_rmin(j)-slab_rmin(nslab))<1D-6.and.&
                        abs(slab_rmax(j)-slab_rmax(nslab))<1D-6.and.&
                        abs(slab_len(j)-slab_len(nslab))<1D-6) then
                        if (all(slab_atms(1:slab_natm(nslab),j)==slab_atms(1:slab_natm(nslab),nslab))) then
                            has_opp=.true.
                            exit
                        end if
                    end if
                end do
                if (has_opp) then
                    write(*,*) "Note: Opposite-direction counterpart of the last region already exists!"
                    cycle
                end if
                nslab=nslab+1
                slab_natm(nslab)=slab_natm(nslab-1)
                slab_atms(1:slab_natm(nslab),nslab)=slab_atms(1:slab_natm(nslab-1),nslab-1)
                slab_dir(nslab)=iopp_dir
                slab_rmin(nslab)=slab_rmin(nslab-1)
                slab_rmax(nslab)=slab_rmax(nslab-1)
                slab_len(nslab)=slab_len(nslab-1)
                cdir=dirlabel(slab_dir(nslab))
                write(*,"(' Added opposite-direction slab region ',i2,' along ',a2)") nslab,cdir
            else if (isel2==1) then
                if (nslab>=maxslabreg) then
                    write(*,*) "Error: Maximum number of slab regions reached!"
                    cycle
                end if
                nslab=nslab+1
                write(*,*) "Input atom list for this surface region, e.g. 1-32, or 'a' for all atoms:"
                read(*,"(a)") c2000tmp
                if (trim(adjustl(c2000tmp))=='a'.or.trim(adjustl(c2000tmp))=='A') then
                    slab_natm(nslab)=ncenter
                    do iatm=1,ncenter
                        slab_atms(iatm,nslab)=iatm
                    end do
                else
                    call str2arr(c2000tmp,nslab_sel)
                    if (nslab_sel<1.or.nslab_sel>ncenter) then
                        write(*,*) "Error: Invalid atom selection!"
                        nslab=nslab-1
                        cycle
                    end if
                    allocate(iatmtmp(nslab_sel))
                    call str2arr(c2000tmp,nslab_sel,iatmtmp)
                    if (any(iatmtmp<1).or.any(iatmtmp>ncenter)) then
                        write(*,*) "Error: Atom index out of range!"
                        deallocate(iatmtmp)
                        nslab=nslab-1
                        cycle
                    end if
                    slab_natm(nslab)=nslab_sel
                    slab_atms(1:nslab_sel,nslab)=iatmtmp(1:nslab_sel)
                    deallocate(iatmtmp)
                end if
                write(*,*) "Input surface normal direction: +X, -X, +Y, -Y, +Z, or -Z (e.g. Z or -Z):"
                read(*,"(a)") c80tmp
                c80tmp=adjustl(c80tmp)
                if (c80tmp(1:1)=='X'.or.c80tmp(1:1)=='x'.or.c80tmp(1:2)=='+X'.or.c80tmp(1:2)=='+x') then
                    slab_dir(nslab)=1
                else if (c80tmp(1:2)=='-X'.or.c80tmp(1:2)=='-x') then
                    slab_dir(nslab)=2
                else if (c80tmp(1:1)=='Y'.or.c80tmp(1:1)=='y'.or.c80tmp(1:2)=='+Y'.or.c80tmp(1:2)=='+y') then
                    slab_dir(nslab)=3
                else if (c80tmp(1:2)=='-Y'.or.c80tmp(1:2)=='-y') then
                    slab_dir(nslab)=4
                else if (c80tmp(1:2)=='-Z'.or.c80tmp(1:2)=='-z') then
                    slab_dir(nslab)=6
                else
                    slab_dir(nslab)=5
                end if
                write(*,*) "Input range (r_min and r_max) above surface in Angstrom, e.g. 2.5 4.5"
                read(*,*) slab_rmin(nslab),slab_rmax(nslab)
                if (slab_rmin(nslab)<0D0.or.slab_rmax(nslab)<=slab_rmin(nslab)) then
                    write(*,*) "Error: Require 0 <= r_min < r_max!"
                    nslab=nslab-1
                    cycle
                end if
                write(*,*) "Input lateral box half-length in Angstrom, e.g. 3.0"
                read(*,*) slab_len(nslab)
                if (slab_len(nslab)<=0D0) then
                    write(*,*) "Error: Length must be positive!"
                    nslab=nslab-1
                    cycle
                end if
                cdir=dirlabel(slab_dir(nslab))
                write(*,"(' Added slab region ',i2,' along ',a2)") nslab,cdir
            end if
        end do
    else if (isel==5.and.isampmode==1) then
        write(*,"(a)") " Input R_min and R_max scale factors (relative to R_vdW), e.g. 1.3 2.3"
        write(*,"(a)") " Note: Set R_max factor to 0 (e.g. 1.3 0) to disable outer cutoff"
        read(*,*) t1,t2
        if (t1<0D0) then
            write(*,*) "Error: R_min scale factor cannot be negative!"
        else if (t2>0D0.and.t2<=t1) then
            write(*,"(a)") " Error: R_max scale factor must be > R_min scale factor (or <= 0 for unlimited)!"
        else
            rmin_scale=t1
            rmax_scale=t2
        end if
    else if (isel==6) then
        write(*,"(a)") " Input grid sampling stride (1 integer for all directions, or 3 integers e.g. 2 2 2 for different directions)"
        read(*,"(a)") c80tmp
        call numdatastr(c80tmp,ndata)
        if (ndata==1) then
            read(c80tmp,*) s1
            if (s1>=1) then
                stride=(/ s1,s1,s1 /)
            else
                write(*,*) "Error: Stride must be >= 1!"
            end if
        else if (ndata>=3) then
            read(c80tmp,*) s1,s2,s3
            if (s1>=1.and.s2>=1.and.s3>=1) then
                stride=(/ s1,s2,s3 /)
            else
                write(*,*) "Error: Stride values must be >= 1!"
            end if
        else
            write(*,*) "Error: Please input 1 or 3 positive integers!"
        end if
    else if (isel==7) then
        write(*,*) "Select charge restraint type:"
        write(*,"(a)") " 0 None"
        write(*,"(a)") " 1 Campana 2009 QEq-based quadratic restraint"
        write(*,"(a)") " 2 Harmonic restraint"
        write(*,"(a)") " 3 Hyperbolic RESP restraint (iterative)"
        read(*,*) isel2
        if (isel2==0) then
            iresttype=0
        else if (isel2==1) then
            iresttype=1
            write(*,*) "Choose weighting scheme for Campana 2009 QEq restraint:"
            write(*,"(a)") " 1 Parabolic RESP equivalent: w_j = 2*a / J_j^00 (Campana 2009 Table 2, recommended a=0.005)"
            write(*,*) "2 Uniform weighting factor w (in a.u.) for all atoms"
            read(*,*) iqeq_wmode
            if (iqeq_wmode==1) then
                write(*,*) "Input weight parameter a (in a.u., e.g. 0.005):"
                read(*,*) qeq_a
            else
                iqeq_wmode=2
                write(*,*) "Input uniform weight w (in a.u., e.g. 0.001):"
                read(*,*) qeq_w
            end if
        else if (isel2==2) then
            iresttype=2
            write(*,*) "Apply harmonic restraint to:  1 Heavy atoms (Z>1)   2 All atoms"
            read(*,*) iharm_scope
            if (iharm_scope/=2) iharm_scope=1
            write(*,"(a)") " Input restraint strength k (e.g. 0.001)"
            read(*,*) harm_strength
            write(*,*) "Input target charge q0 (e.g. 0.0)"
            read(*,*) harm_target
        else if (isel2==3) then
            iresttype=3
            write(*,"(a)") " Input hyperbolic restraint strength a and tightness b, e.g. 0.0005 0.1"
            write(*,"(a)") " Pressing ENTER button directly will use default values (a=0.0005, b=0.1)"
            read(*,"(a)") c80tmp
            call numdatastr(c80tmp,ndata)
            if (ndata==0) then
                hyper_a=0.0005D0
                hyper_b=0.1D0
            else if (ndata==1) then
                read(c80tmp,*) hyper_a
                hyper_b=0.1D0
            else
                read(c80tmp,*) hyper_a,hyper_b
            end if
        end if
    else if (isel==8) then
        write(*,*) "Select atom equivalence constraint option"
        write(*,*) "0 None"
        write(*,"(a)") " 1 Load equivalence constraints from plain text file (same format as RESP eqvcons.txt)"
        write(*,*) "2 Define equivalence groups interactively"
        write(*,*) "3 Constrain all atoms of the same chemical element to have identical charges"
        read(*,*) isel2
        if (isel2==0) then
            ieqvcons=0
        else if (isel2==1) then
            write(*,*) "Input path of equivalence constraint file"
            write(*,*) "Pressing ENTER button will use eqvcons.txt in current folder"
            do while(.true.)
                read(*,"(a)") eqvconsfile
                if (eqvconsfile==" ") eqvconsfile="eqvcons.txt"
                inquire(file=eqvconsfile,exist=alive)
                if (alive) exit
                write(*,*) "Error: Cannot find the file, input again"
            end do
            ieqvcons=1
        else if (isel2==2) then
            allocate(atom_mapped(ncenter))
            atom_mapped=0
            neqvlist=0
            eqvlistlen=0
            eqvlist=0
            write(*,*) "Input each group of equivalent atom indices (e.g. 1,3-6), or input ""q"" to finish"
            do while(.true.)
                read(*,"(a)") c2000tmp
                if (trim(adjustl(c2000tmp))=='q'.or.trim(adjustl(c2000tmp))=='Q') exit
                call str2arr(c2000tmp,ndata)
                if (ndata<2) then
                    write(*,*) "Please specify at least 2 atoms per group (or ""q"" to finish)"
                    cycle
                end if
                allocate(iatmtmp(ndata))
                call str2arr(c2000tmp,ndata,iatmtmp)
                if (any(iatmtmp<1).or.any(iatmtmp>ncenter)) then
                    write(*,*) "Error: Atom index out of range!"
                    deallocate(iatmtmp)
                    cycle
                end if
                if (any(atom_mapped(iatmtmp(1:ndata))/=0)) then
                    write(*,*) "Error: Some atom(s) already belong to another equivalence group!"
                    deallocate(iatmtmp)
                    cycle
                end if
                neqvlist=neqvlist+1
                eqvlistlen(neqvlist)=ndata
                eqvlist(1:ndata,neqvlist)=iatmtmp(1:ndata)
                atom_mapped(iatmtmp(1:ndata))=1
                deallocate(iatmtmp)
            end do
            do iatm=1,ncenter
                if (atom_mapped(iatm)==0) then
                    neqvlist=neqvlist+1
                    eqvlistlen(neqvlist)=1
                    eqvlist(1,neqvlist)=iatm
                end if
            end do
            deallocate(atom_mapped)
            ieqvcons=2
        else if (isel2==3) then
            ieqvcons=3
        end if
    else if (isel==9) then
        write(*,*) "Select atom/fragment charge constraint option:"
        write(*,*) "0 None (only total cell charge constraint)"
        write(*,"(a)") " 1 Load charge constraints from plain text file (same format as chgcons.txt in RESP module)"
        write(*,*) "2 Define charge constraints interactively"
        read(*,*) isel2
        if (isel2==0) then
            ichgcons=0
            nchgcons=0
        else if (isel2==1) then
            write(*,*) "Input path of charge constraint file (e.g. chgcons.txt)"
            do while(.true.)
                read(*,"(a)") chgconsfile
                inquire(file=chgconsfile,exist=alive)
                if (alive) exit
                write(*,*) "Error: Cannot find the file, input again"
            end do
            ichgcons=1
        else if (isel2==2) then
            nchgcons=0
            write(*,"(a)") " Input atom list (e.g. 1-4,9) (or ""q"" to finish)"
            do while(.true.)
                read(*,"(a)") c2000tmp
                if (trim(adjustl(c2000tmp))=='q'.or.trim(adjustl(c2000tmp))=='Q') exit
                call str2arr(c2000tmp,ndata)
                if (ndata<1.or.ndata>ncenter) then
                    write(*,*) "Error: Invalid atom list! Input again (or ""q"" to finish)"
                    cycle
                end if
                allocate(iatmtmp(ndata))
                call str2arr(c2000tmp,ndata,iatmtmp)
                if (any(iatmtmp<1).or.any(iatmtmp>ncenter)) then
                    write(*,*) "Error: Atom index out of range! Input again (or ""q"" to finish)"
                    deallocate(iatmtmp)
                    cycle
                end if
                if (nchgcons>=maxchgcons) then
                    write(*,*) "Error: Maximum number of constraints reached!"
                    deallocate(iatmtmp)
                    exit
                end if
                nchgcons=nchgcons+1
                chgconsnatm(nchgcons)=ndata
                chgconsatm(1:ndata,nchgcons)=iatmtmp(1:ndata)
                deallocate(iatmtmp)
                write(*,*) "Input constrained total charge for these atom(s), e.g. 1.0"
                read(*,*) chgconsval(nchgcons)
                write(*,*) "Input atom list (or ""q"" to finish)"
            end do
            if (nchgcons>0) then
                ichgcons=2
            else
                ichgcons=0
            end if
        end if
    else if (isel==10) then
        write(*,*) "Choose potential sign convention of currently loaded grid data"
        write(*,"(a)") " 1 Electron potential energy (-ESP), e.g. CP2K V_HARTREE_CUBE or raw VASP LOCPOT"
        write(*,*) "2 Electrostatic potential (+ESP)"
        read(*,*) isel2
        if (isel2==1) ipot_sign=-1
        if (isel2==2) ipot_sign=1
        write(*,*) "Choose energy/potential unit of currently loaded grid data"
        write(*,*) "1 Atomic units (Hartree / e)"
        write(*,*) "2 eV (raw VASP LOCPOT without unit conversion)"
        read(*,*) isel2
        if (isel2==1) ipot_unit=0
        if (isel2==2) ipot_unit=1
    else if (isel==11) then
        ioutfitpt=1-ioutfitpt
    else if (isel==1) then
        !==================== Start REPEAT calculation ====================
        call walltime(nwall1)

        !1. Prepare vdW radii (if sphere sampling)
        if (isampmode==1) then
            call repeat_get_vdwr(iradtype,rvdw_bohr,custradfile,ierr)
            if (ierr/=0) then
                write(*,*) "Error: Failed to load vdW radii!"
                cycle REPEATcyc
            end if
            use_rmax=(rmax_scale>0D0)
            write(*,*)
            write(*,*) "Sphere sampling radii for elements present in system:"
            if (use_rmax) then
                write(*,*) "  Element      R_vdW [Ang]      R_min [Ang]      R_max [Ang]"
            else
                write(*,*) "  Element      R_vdW [Ang]      R_min [Ang]      R_max [Ang]"
            end if
            do iele=0,nelesupp
                if (any(a(1:ncenter)%index==iele)) then
                    if (use_rmax) then
                        write(*,"(4x,a2,7x,f12.5,5x,f12.5,5x,f12.5)") ind2name(iele),&
                        rvdw_bohr(iele)*b2a,rvdw_bohr(iele)*rmin_scale*b2a,rvdw_bohr(iele)*rmax_scale*b2a
                    else
                        write(*,"(4x,a2,7x,f12.5,5x,f12.5,7x,'Unlimited')") ind2name(iele),&
                        rvdw_bohr(iele)*b2a,rvdw_bohr(iele)*rmin_scale*b2a
                    end if
                end if
            end do
            do iatm=1,ncenter
                iele=a(iatm)%index
                if (iele<0.or.iele>nelesupp) iele=0
                rmin_atm(iatm)=rvdw_bohr(iele)*rmin_scale
                if (use_rmax) then
                    rmax_atm(iatm)=rvdw_bohr(iele)*rmax_scale
                else
                    rmax_atm(iatm)=-1D0
                end if
            end do
        else
            if (nslab<1) then
                write(*,*) "Error: No slab sampling regions are defined!"
                cycle REPEATcyc
            end if
            !Load atomic vdW radii as inner exclusion safeguard against penetrating protruding surface groups
            call repeat_get_vdwr(iradtype,rvdw_bohr,custradfile,ierr)
            if (ierr/=0) then
                call repeat_get_vdwr(1,rvdw_bohr," ",ierr)
            end if
            do iatm=1,ncenter
                iele=a(iatm)%index
                if (iele<0.or.iele>nelesupp) iele=0
                rmin_atm(iatm)=rvdw_bohr(iele)
            end do
            rmax_atm=0D0
            use_rmax=.false.
        end if

        !2. Prepare Ewald geometry and Wigner-Seitz shift list
        call repeat_setup_ewald(cellv,&
            Hinv,hperp,vol,detH,is_ortho,alpha_ew,rcut_ew,kcut_ew,Lvec,nL,klist,wk,nk,ierr)
        if (ierr/=0) then
            write(*,*) "Error: Failed to initialize periodic cell / Ewald summation!"
            cycle REPEATcyc
        end if
        call repeat_build_ws_shifts(cellv,Hinv,hperp,is_ortho,ws_shifts,nws)

        !3. Select valid fitting grid points
        pot_scale=dble(ipot_sign)
        if (ipot_unit==1) pot_scale=pot_scale/au2eV

        write(*,*)
        write(*,*) "Selecting periodic fitting grid points..."
        call repeat_select_points(ncenter,xyz_bohr,cellv,Hinv,orgvec,stride,&
            isampmode,rmin_atm,rmax_atm,use_rmax,&
            nslab,maxslabreg,slab_natm,slab_atms,slab_dir,slab_rmin/b2a,slab_rmax/b2a,slab_len/b2a,&
            ws_shifts,nws,pot_scale,nfitpt,fit_xyz,fit_qm)

        write(*,"(' Number of considered fitting points:',i10,'  (out of',i10,' total points)')") &
            nfitpt,nx*ny*nz
        if (nfitpt<ncenter) then
            write(*,*) "Error: Too few considered fitting points found for charge fitting!"
            write(*,"(a)") " Hint: Try reducing stride (e.g. 1 1 1), adjusting R_min/R_max, or checking cell/slab settings"
            if (allocated(ws_shifts)) deallocate(ws_shifts)
            if (allocated(Lvec)) deallocate(Lvec)
            if (allocated(klist)) deallocate(klist)
            if (allocated(wk)) deallocate(wk)
            if (allocated(fit_xyz)) deallocate(fit_xyz)
            if (allocated(fit_qm)) deallocate(fit_qm)
            cycle REPEATcyc
        end if

        !4. Assemble centered REPEAT linear system via chunked OpenMP + BLAS-3 Ewald summation
        !write(*,"(' Ewald parameters: alpha=',f8.4,' Bohr^-1,  R_cut=',f7.2,' Ang,  nL=',i5,',  nk=',i6)") &
        !    alpha_ew,rcut_ew*b2a,nL,nk
        write(*,*) "Evaluating periodic Ewald potential and assembling REPEAT linear system..."
        allocate(A_base(ncenter,ncenter),B_base(ncenter),mean_phi(ncenter),atmchg(ncenter))
        call repeat_assemble_system(ncenter,xyz_bohr,cellv,Hinv,vol,alpha_ew,rcut_ew,&
            Lvec,nL,klist,wk,nk,nfitpt,fit_xyz,fit_qm,A_base,B_base,mean_phi,mean_qm)

        !5. Prepare equivalence constraints
        if (ieqvcons==0) then
            neqvlist=ncenter
            do iatm=1,ncenter
                eqvlistlen(iatm)=1
                eqvlist(1,iatm)=iatm
            end do
        else if (ieqvcons==3) then
            allocate(elem2cls(0:nelesupp))
            elem2cls=0
            neqvlist=0
            eqvlistlen=0
            eqvlist=0
            do iatm=1,ncenter
                iele=a(iatm)%index
                if (iele<0.or.iele>nelesupp) iele=0
                if (elem2cls(iele)==0) then
                    neqvlist=neqvlist+1
                    elem2cls(iele)=neqvlist
                end if
                ieqv=elem2cls(iele)
                eqvlistlen(ieqv)=eqvlistlen(ieqv)+1
                eqvlist(eqvlistlen(ieqv),ieqv)=iatm
            end do
            deallocate(elem2cls)
        else if (ieqvcons==1) then
            allocate(atom_mapped(ncenter))
            atom_mapped=0
            neqvlist=0
            eqvlistlen=0
            eqvlist=0
            open(10,file=eqvconsfile,status="old")
            do while(.true.)
                read(10,"(a)",iostat=ierr) c2000tmp
                if (ierr/=0) exit
                if (len_trim(c2000tmp)==0) cycle
                call str2arr(c2000tmp,ndata)
                if (ndata<1) cycle
                allocate(iatmtmp(ndata))
                call str2arr(c2000tmp,ndata,iatmtmp)
                if (any(iatmtmp<1).or.any(iatmtmp>ncenter)) then
                    write(*,*) "Error: Atom index out of range in equivalence constraint file!"
                    close(10); deallocate(iatmtmp,atom_mapped)
                    goto 900
                end if
                if (any(atom_mapped(iatmtmp(1:ndata))/=0)) then
                    write(*,*) "Error: Overlapping atoms in equivalence constraint file!"
                    close(10); deallocate(iatmtmp,atom_mapped)
                    goto 900
                end if
                neqvlist=neqvlist+1
                eqvlistlen(neqvlist)=ndata
                eqvlist(1:ndata,neqvlist)=iatmtmp(1:ndata)
                atom_mapped(iatmtmp(1:ndata))=1
                deallocate(iatmtmp)
            end do
            close(10)
            do iatm=1,ncenter
                if (atom_mapped(iatm)==0) then
                    neqvlist=neqvlist+1
                    eqvlistlen(neqvlist)=1
                    eqvlist(1,neqvlist)=iatm
                end if
            end do
            deallocate(atom_mapped)
        end if

        !6. Prepare extra charge constraints (from file if ichgcons==1)
        if (ichgcons==0) then
            nchgcons=0
        else if (ichgcons==1) then
            nchgcons=0
            open(10,file=chgconsfile,status="old")
            do while(.true.)
                read(10,"(a)",iostat=ierr) c200tmp
                if (ierr/=0) exit
                c200tmp=adjustl(c200tmp)
                if (len_trim(c200tmp)==0) cycle
                isep=index(trim(c200tmp),' ',back=.true.)
                if (isep<=1) cycle
                call str2arr(c200tmp(1:isep-1),ndata)
                if (ndata<1.or.ndata>ncenter) cycle
                if (nchgcons>=maxchgcons) exit
                nchgcons=nchgcons+1
                chgconsnatm(nchgcons)=ndata
                call str2arr(c200tmp(1:isep-1),ndata,chgconsatm(1:ndata,nchgcons))
                read(c200tmp(isep+1:),*) chgconsval(nchgcons)
            end do
            close(10)
            write(*,"(' Loaded',i4,' extra charge constraint(s) from file.')") nchgcons
        end if

        !7. Prepare QEq parameters if Campana 2009 QEq restraint is selected
        chiparm_qeq=0D0
        Jparm_qeq=0D0
        if (iresttype==1) then
            call genQEqparm(1,nparm_qeq,chiparm_qeq,Jparm_qeq,Rparm_qeq,qmin_qeq,qmax_qeq)
            do iatm=1,ncenter
                iele=a(iatm)%index
                if (iele<1.or.iele>103.or.Jparm_qeq(iele)<=0D0) then
                    write(*,"(' Error: QEq restraint parameters unavailable for element ',a2)") a(iatm)%name
                    goto 900
                end if
            end do
        end if

        !8. Solve REPEAT equations
        !Compute volume-integral normalization factor eta_grid = dV_0 / dV_eff (reference dV_0 = 0.005 Bohr^3,
        !i.e. rho_0 = 200 pts/Bohr^3) so restraint strength is invariant to grid density, stride, supercell size, and vacuum padding
        nx_s=(nx-1)/stride(1)+1
        ny_s=(ny-1)/stride(2)+1
        nz_s=(nz-1)/stride(3)+1
        dV_eff=vol/(dble(nx_s)*dble(ny_s)*dble(nz_s))
        rest_scale=0.005D0/dV_eff
        if (iresttype/=0) then
            write(*,"(' Restraint volume-integral normalization (dV_0/dV_eff):',f10.4,'  (dV_eff =',f9.5,' Bohr^3)')") &
                rest_scale,dV_eff
        end if
        write(*,*) "Solving REPEAT linear equations..."
        call repeat_solve_charges(ncenter,a(1:ncenter)%index,rest_scale,A_base,B_base,qtot,&
            iresttype,iqeq_wmode,qeq_a,qeq_w,chiparm_qeq,Jparm_qeq,&
            harm_strength,harm_target,iharm_scope,hyper_a,hyper_b,max_resp_iter,resp_conv,&
            neqvlist,eqvlistlen,eqvlist,nchgcons,maxchgcons,chgconsnatm,chgconsatm,chgconsval,&
            atmchg,niter_used,ierr)
        if (ierr/=0) then
            write(*,"(a)") " Error: Linear system solver (DGESV) failed (singular matrix or incompatible constraints)!"
            write(*,"(a)") " Hint: Check for buried atoms with zero sensitivity &
            &(try adding restraint/equivalence) or redundant constraints"
            goto 900
        end if

        !9. Evaluate fitting accuracy statistics (RMSE, RRMS, delta_phi)
        write(*,*) "Evaluating fitted ESP and fitting error statistics..."
        allocate(fit_pot(nfitpt))
        call repeat_eval_fit_stats(ncenter,xyz_bohr,cellv,Hinv,vol,alpha_ew,rcut_ew,&
            Lvec,nL,klist,wk,nk,nfitpt,fit_xyz,fit_qm,atmchg,mean_phi,mean_qm,&
            delta_phi,rmse,rrms_raw,rrms_cen,max_err,fit_pot)

        call walltime(nwall2)

        !10. Display results
        write(*,*)
        if (iresttype==3) write(*,"(' Hyperbolic RESP-REPEAT converged in',i4,' iteration(s)')") niter_used
        write(*,"(' REPEAT calculation finished in',i5,' s.')") max(0,nwall2-nwall1)
        write(*,*)
        write(*,*) "   Atom        REPEAT charge"
        do iatm=1,ncenter
            write(*,"(i6,'(',a2,')',f16.8)") iatm,a(iatm)%name,atmchg(iatm)
        end do
        write(*,"(/,' Sum of atomic charges:',f15.8)") sum(atmchg(1:ncenter))
        if (allocated(frag1)) then
            write(*,"(' Fragment charge:      ',f15.8)") sum(atmchg(frag1))
        end if
        write(*,*)
        write(*,"(' Optimal potential offset (delta_phi):',f14.8,' a.u. (',f12.6,' eV)')") delta_phi,delta_phi*au2eV
        write(*,"(' Fitting RMSE:        ',es13.5,' a.u. (',f10.4,' kcal/mol,',f10.5,' eV)')") &
            rmse,rmse*au2kcal,rmse*au2eV
        write(*,"(' Max absolute potential error:        ',es13.5,' a.u. (',f10.4,' kcal/mol)')") &
            max_err,max_err*au2kcal
        !write(*,"(' Relative RMS (RRMS, CP2K/Campana):   ',es13.5,'  (',f8.4,' %)')") rrms_raw,rrms_raw*100D0
        write(*,"(' Relative RMS (RRMS, mean-centered):  ',es13.5,'  (',f8.4,' %)')") rrms_cen,rrms_cen*100D0

        !11. Optional export of fitting points / fitted potential
        if (ioutfitpt==1) then
            do while(.true.)
                write(*,*)
                write(*,*) "0 Continue"
                write(*,"(a)") " 1 Export atoms and fitting points to REPEAT_fitpt.xyz (Angstrom)"
                write(*,"(a)") " 2 Export fitting points with QM ESP, fitted ESP (+offset), and error to REPEAT_fitpt.txt (a.u.)"
                write(*,*) "3 Export fitting points with absolute ESP error (kcal/mol) to REPEAT_err.pqr"
                read(*,*) ides
                if (ides==0) then
                    exit
                else if (ides==1) then
                    open(10,file="REPEAT_fitpt.xyz",status="replace")
                    write(10,"(i12)") ncenter+nfitpt
                    write(10,"(a)") "Atoms and REPEAT fitting points (Angstrom)"
                    do iatm=1,ncenter
                        write(10,"(a2,3f12.5)") a(iatm)%name,xyz_bohr(1:3,iatm)*b2a
                    end do
                    do i=1,nfitpt
                        write(10,"('X ',3f12.5)") fit_xyz(1:3,i)*b2a
                    end do
                    close(10)
                    write(*,*) "Exported to REPEAT_fitpt.xyz in current folder"
                else if (ides==2) then
                    open(10,file="REPEAT_fitpt.txt",status="replace")
                    write(10,"(i12)") nfitpt
                    do i=1,nfitpt
                        write(10,"(3f12.6,3f16.8)") fit_xyz(1:3,i),fit_qm(i),fit_pot(i)+delta_phi,&
                            fit_qm(i)-(fit_pot(i)+delta_phi)
                    end do
                    close(10)
                    write(*,"(a)") " Exported to REPEAT_fitpt.txt (columns: X Y Z [Bohr], phi_QM, phi_fit+offset, diff [a.u.])."
                else if (ides==3) then
                    open(10,file="REPEAT_err.pqr",status="replace")
                    do i=1,nfitpt
                        write(10,"(a6,i5,1x,a4,1x,a3,1x,a1,i4,4x,3f8.3,f13.8,f9.3,a2)") &
                        "HETATM",mod(i-1,99999)+1," O  ","MOL","A",1,fit_xyz(1:3,i)*b2a,&
                        abs(fit_qm(i)-(fit_pot(i)+delta_phi))*au2kcal,0.1D0,"O "
                    end do
                    close(10)
                    write(*,"(a)") " Exported to REPEAT_err.pqr (charge column = |phi_QM - phi_fit - offset| in kcal/mol)."
                end if
            end do
        end if

        !12. Export .chg file
        call outatmchg(10,atmchg(1:ncenter))

900     if (allocated(ws_shifts)) deallocate(ws_shifts)
        if (allocated(Lvec)) deallocate(Lvec)
        if (allocated(klist)) deallocate(klist)
        if (allocated(wk)) deallocate(wk)
        if (allocated(fit_xyz)) deallocate(fit_xyz)
        if (allocated(fit_qm)) deallocate(fit_qm)
        if (allocated(fit_pot)) deallocate(fit_pot)
        if (allocated(A_base)) deallocate(A_base)
        if (allocated(B_base)) deallocate(B_base)
        if (allocated(mean_phi)) deallocate(mean_phi)
        if (allocated(atmchg)) deallocate(atmchg)
    end if
end do REPEATcyc

deallocate(slab_atms,eqvlist,eqvlistlen,chgconsatm,chgconsnatm)
end subroutine


!!---- Dynamically determine default grid sampling stride (X,Y,Z) based on grid size and spacing
!! Defaults to 1 1 1 when total grid count <= ngrid_target; for denser/larger grids, increases stride
!! along the finest axis (and any axis within 25% of its effective spacing to preserve symmetry).
subroutine repeat_auto_stride(stride)
use defvar
implicit none
integer,intent(out) :: stride(3)

real*8,parameter :: ngrid_target=6.0D5
real*8 :: h0(3),heff(3),hmin,neff
integer :: ngrid(3),k
logical :: can_inc(3)

stride=(/ 1,1,1 /)
ngrid=(/ nx,ny,nz /)
h0(1)=sqrt(dot_product(gridv1,gridv1))
h0(2)=sqrt(dot_product(gridv2,gridv2))
h0(3)=sqrt(dot_product(gridv3,gridv3))

do while(.true.)
    neff=dble((ngrid(1)+stride(1)-1)/stride(1)) * &
         dble((ngrid(2)+stride(2)-1)/stride(2)) * &
         dble((ngrid(3)+stride(3)-1)/stride(3))
    if (neff<=ngrid_target) exit

    can_inc=(ngrid/stride>=16)
    if (.not.any(can_inc)) can_inc=(stride<ngrid)
    if (.not.any(can_inc)) exit

    heff=h0*dble(stride)
    hmin=huge(1D0)
    do k=1,3
        if (can_inc(k).and.heff(k)<hmin) hmin=heff(k)
    end do
    do k=1,3
        if (can_inc(k).and.heff(k)<=1.25D0*hmin) stride(k)=stride(k)+1
    end do
end do
end subroutine


!!---- Detect potential sign convention by comparing grid values at atomic nuclei vs global grid average
!! Near nuclei: ESP (+phi) has positive peaks (v_nuc > v_all), whereas electron potential (-ESP) has negative wells (v_nuc < v_all).
subroutine repeat_detect_pot_sign(natm,xyz_bohr,cellv,orgvec,isign_auto,v_nuc_avg,v_all_avg,ierr)
use defvar
implicit none
integer,intent(in) :: natm
real*8,intent(in) :: xyz_bohr(3,natm),cellv(3,3),orgvec(3)
integer,intent(out) :: isign_auto,ierr
real*8,intent(out) :: v_nuc_avg,v_all_avg

real*8 :: a1(3),a2(3),a3(3),c23(3),c31(3),c12(3),Hinv(3,3),detH,rrel(3),s(3)
integer :: iatm,ix,iy,iz

ierr=0
isign_auto=-1
v_nuc_avg=0D0
v_all_avg=0D0

a1=cellv(:,1); a2=cellv(:,2); a3=cellv(:,3)
c23=(/ a2(2)*a3(3)-a2(3)*a3(2), a2(3)*a3(1)-a2(1)*a3(3), a2(1)*a3(2)-a2(2)*a3(1) /)
c31=(/ a3(2)*a1(3)-a3(3)*a1(2), a3(3)*a1(1)-a3(1)*a1(3), a3(1)*a1(2)-a3(2)*a1(1) /)
c12=(/ a1(2)*a2(3)-a1(3)*a2(2), a1(3)*a2(1)-a1(1)*a2(3), a1(1)*a2(2)-a1(2)*a2(1) /)
detH=dot_product(a1,c23)
if (abs(detH)<1D-10) then
    ierr=1
    return
end if
Hinv(1,:)=c23/detH
Hinv(2,:)=c31/detH
Hinv(3,:)=c12/detH

v_all_avg=sum(cubmat)/dble(nx*ny*nz)
v_nuc_avg=0D0
do iatm=1,natm
    rrel=xyz_bohr(:,iatm)-orgvec
    s=matmul(Hinv,rrel)
    s=s-floor(s)
    ix=modulo(nint(s(1)*dble(nx)),nx)+1
    iy=modulo(nint(s(2)*dble(ny)),ny)+1
    iz=modulo(nint(s(3)*dble(nz)),nz)+1
    v_nuc_avg=v_nuc_avg+cubmat(ix,iy,iz)
end do
v_nuc_avg=v_nuc_avg/dble(natm)

if (v_nuc_avg<=v_all_avg) then
    isign_auto=-1 !Negative well at nuclei -> electron potential (-ESP)
else
    isign_auto=1  !Positive peak at nuclei -> electrostatic potential (+ESP)
end if
end subroutine


!!---- Populate van der Waals radii table (in Bohr) for REPEAT sphere sampling
!! iradtype=1: Cambridge Structural Database
!! iradtype=2: UFF (Rappe et al. 1992, Multiwfn vdwr_UFF)
!! iradtype=3: Bondi (Multiwfn vdwr)
!! iradtype=4: Customized external file (Angstrom, fallback to Cambridge for unlisted elements)
subroutine repeat_get_vdwr(iradtype,rvdw_bohr,custfile,ierr)
use defvar
use util
implicit none
integer,intent(in) :: iradtype
real*8,intent(out) :: rvdw_bohr(0:nelesupp)
character(len=*),intent(in) :: custfile
integer,intent(out) :: ierr

!Exact CAMBRIDGE vdW radii (Z=1..118, in Angstrom):
!Bondi (1964) + Rowland & Taylor (1996, H=1.09) + Mantina et al. (2009) + 1.2*metallic_radius rounded to 0.01 Ang
real*8,parameter :: vdw_cambridge_ang(118)=(/ &
    1.09D0,1.40D0,1.82D0,1.53D0,1.92D0,1.70D0,1.55D0,1.52D0,1.47D0,1.54D0,& ! 1-10
    2.27D0,1.73D0,1.84D0,2.10D0,1.80D0,1.80D0,1.75D0,1.88D0,2.75D0,2.31D0,& !11-20
    2.11D0,1.76D0,1.61D0,1.54D0,1.52D0,1.51D0,1.50D0,1.63D0,1.40D0,1.39D0,& !21-30
    1.87D0,2.11D0,1.85D0,1.90D0,1.85D0,2.02D0,3.03D0,2.49D0,2.16D0,1.92D0,& !31-40
    1.75D0,1.67D0,1.63D0,1.61D0,1.61D0,1.63D0,1.72D0,1.58D0,1.93D0,2.17D0,& !41-50
    2.06D0,2.06D0,1.98D0,2.16D0,3.43D0,2.68D0,2.24D0,2.18D0,2.19D0,2.18D0,& !51-60
    2.20D0,2.16D0,2.16D0,2.16D0,2.13D0,2.14D0,2.11D0,2.11D0,2.11D0,2.11D0,& !61-70
    2.09D0,1.91D0,1.75D0,1.67D0,1.64D0,1.62D0,1.63D0,1.75D0,1.66D0,1.55D0,& !71-80
    1.96D0,2.02D0,2.07D0,1.97D0,2.02D0,2.20D0,3.48D0,2.83D0,2.00D0,2.00D0,& !81-90
    1.96D0,1.86D0,1.86D0,1.91D0,2.08D0,2.09D0,2.04D0,2.23D0,2.23D0,2.00D0,& !91-100
    2.00D0,2.00D0,2.00D0,2.00D0,2.00D0,2.00D0,2.00D0,2.00D0,2.00D0,2.00D0,& !101-110
    2.00D0,2.00D0,2.00D0,2.00D0,2.00D0,2.00D0,2.00D0,2.00D0 /)              !111-118

character(len=200) :: line
character(len=20) :: elestr
real*8 :: rval
integer :: iele,ios,i
logical :: fexist

ierr=0
rvdw_bohr=2.0D0/b2a
rvdw_bohr(0)=0.3D0/b2a

if (iradtype==1.or.iradtype==4) then
    rvdw_bohr(1:118)=vdw_cambridge_ang(1:118)/b2a
    if (iradtype==4) then
        inquire(file=custfile,exist=fexist)
        if (.not.fexist) then
            ierr=1
            return
        end if
        open(10,file=custfile,status="old",iostat=ios)
        if (ios/=0) then
            ierr=1
            return
        end if
        do while(.true.)
            read(10,"(a)",iostat=ios) line
            if (ios/=0) exit
            line=adjustl(line)
            if (len_trim(line)==0) cycle
            if (line(1:1)=='#'.or.line(1:1)=='!') cycle
            read(line,*,iostat=ios) elestr,rval
            if (ios/=0) cycle
            if (rval<=0D0) cycle
            call lc2uc(elestr(1:1))
            if (len_trim(elestr)>=2) call uc2lc(elestr(2:2))
            do iele=1,nelesupp
                if (trim(adjustl(ind2name(iele)))==trim(adjustl(elestr))) then
                    rvdw_bohr(iele)=rval/b2a
                    exit
                end if
            end do
        end do
        close(10)
    end if
else if (iradtype==2) then
    rvdw_bohr(0:nelesupp)=vdwr_UFF(0:nelesupp)
else if (iradtype==3) then
    rvdw_bohr(0:nelesupp)=vdwr(0:nelesupp)
else
    rvdw_bohr(1:118)=vdw_cambridge_ang(1:118)/b2a
end if
!Ensure no uninitialized zero radius
do i=1,nelesupp
    if (rvdw_bohr(i)<=0D0) rvdw_bohr(i)=2.0D0/b2a
end do
end subroutine


!!---- Build exact Wigner-Seitz lattice shift list for shortest periodic distance in arbitrary triclinic cell
!! Uses rigorous bound: |d0+L|^2 <= |d0|^2 for some d0 in [-0.5,0.5]^3 requires |L|^2 <= |a1.L| + |a2.L| + |a3.L|.
subroutine repeat_build_ws_shifts(cellv,Hinv,hperp,is_ortho,ws_shifts,nws)
implicit none
real*8,intent(in) :: cellv(3,3),Hinv(3,3),hperp(3)
logical,intent(in) :: is_ortho
real*8,allocatable,intent(out) :: ws_shifts(:,:)
integer,intent(out) :: nws

real*8 :: a1(3),a2(3),a3(3),dv(3),d_max,d_diag,l2,rhs_bound
integer :: n1,n2,n3,nr1,nr2,nr3,s2,s3,idx

if (is_ortho) then
    nws=1
    allocate(ws_shifts(3,1))
    ws_shifts(:,1)=0D0
    return
end if

a1=cellv(:,1); a2=cellv(:,2); a3=cellv(:,3)
!Longest half body diagonal over all 4 combinations
d_max=0D0
do s2=-1,1,2
    do s3=-1,1,2
        dv=a1+dble(s2)*a2+dble(s3)*a3
        d_diag=0.5D0*sqrt(dot_product(dv,dv))
        if (d_diag>d_max) d_max=d_diag
    end do
end do

nr1=max(1,min(15,ceiling(d_max/hperp(1)+0.5D0)))
nr2=max(1,min(15,ceiling(d_max/hperp(2)+0.5D0)))
nr3=max(1,min(15,ceiling(d_max/hperp(3)+0.5D0)))

nws=1 !Always include (0,0,0) first
do n1=-nr1,nr1
    do n2=-nr2,nr2
        do n3=-nr3,nr3
            if (n1==0.and.n2==0.and.n3==0) cycle
            dv=dble(n1)*a1+dble(n2)*a2+dble(n3)*a3
            l2=dot_product(dv,dv)
            rhs_bound=abs(dot_product(a1,dv))+abs(dot_product(a2,dv))+abs(dot_product(a3,dv))
            if (l2<=(1D0+1D-7)*rhs_bound) nws=nws+1
        end do
    end do
end do

allocate(ws_shifts(3,nws))
ws_shifts(:,1)=0D0
idx=1
do n1=-nr1,nr1
    do n2=-nr2,nr2
        do n3=-nr3,nr3
            if (n1==0.and.n2==0.and.n3==0) cycle
            dv=dble(n1)*a1+dble(n2)*a2+dble(n3)*a3
            l2=dot_product(dv,dv)
            rhs_bound=abs(dot_product(a1,dv))+abs(dot_product(a2,dv))+abs(dot_product(a3,dv))
            if (l2<=(1D0+1D-7)*rhs_bound) then
                idx=idx+1
                ws_shifts(:,idx)=dv
            end if
        end do
    end do
end do
!Suppress unused argument warning
if (abs(Hinv(1,1))<-1D0) ws_shifts(:,1)=0D0
end subroutine


!!---- Setup automatic high-precision 3D periodic Ewald summation parameters and real/reciprocal lattice vector lists
subroutine repeat_setup_ewald(cellv,&
    Hinv,hperp,vol,detH,is_ortho,alpha,rcut,kcut,Lvec,nL,klist,wk,nk,ierr)
implicit none
real*8,intent(in) :: cellv(3,3)
real*8,intent(out) :: Hinv(3,3),hperp(3),vol,detH,alpha,rcut,kcut
logical,intent(out) :: is_ortho
real*8,allocatable,intent(out) :: Lvec(:,:),klist(:,:),wk(:)
integer,intent(out) :: nL,nk,ierr

real*8,parameter :: pi=3.14159265358979323846D0
real*8,parameter :: twopi=6.28318530717958647692D0
real*8,parameter :: ewald_p=5.5D0
real*8 :: a1(3),a2(3),a3(3),c23(3),c31(3),c12(3),b1(3),b2(3),b3(3)
real*8 :: na1,na2,na3,d_max,d_diag,dv(3),kv(3),rcutL,rcutL2,kcut2,k2
integer :: s2,s3,nr1,nr2,nr3,nk1,nk2,nk3,n1,n2,n3,m1,m2,m3,iL,ik

ierr=0
nL=0; nk=0
a1=cellv(:,1); a2=cellv(:,2); a3=cellv(:,3)
c23=(/ a2(2)*a3(3)-a2(3)*a3(2), a2(3)*a3(1)-a2(1)*a3(3), a2(1)*a3(2)-a2(2)*a3(1) /)
c31=(/ a3(2)*a1(3)-a3(3)*a1(2), a3(3)*a1(1)-a3(1)*a1(3), a3(1)*a1(2)-a3(2)*a1(1) /)
c12=(/ a1(2)*a2(3)-a1(3)*a2(2), a1(3)*a2(1)-a1(1)*a2(3), a1(1)*a2(2)-a1(2)*a2(1) /)

detH=dot_product(a1,c23)
vol=abs(detH)
if (vol<1D-8) then
    ierr=1
    return
end if

b1=(twopi/detH)*c23
b2=(twopi/detH)*c31
b3=(twopi/detH)*c12
Hinv(1,:)=b1/twopi
Hinv(2,:)=b2/twopi
Hinv(3,:)=b3/twopi
hperp(1)=twopi/sqrt(dot_product(b1,b1))
hperp(2)=twopi/sqrt(dot_product(b2,b2))
hperp(3)=twopi/sqrt(dot_product(b3,b3))

na1=sqrt(dot_product(a1,a1))
na2=sqrt(dot_product(a2,a2))
na3=sqrt(dot_product(a3,a3))
is_ortho=(abs(dot_product(a1,a2))<1D-8*na1*na2).and.&
         (abs(dot_product(a1,a3))<1D-8*na1*na3).and.&
         (abs(dot_product(a2,a3))<1D-8*na2*na3)

!Automatic high-precision Ewald: balance compact real-space sum with fast BLAS-3 recip sum (~12-digit precision)
alpha=2.8D0/(vol**(1D0/3D0))
rcut=ewald_p/alpha
kcut=2D0*ewald_p*alpha

!Real-space lattice shift vectors: exact bound |L| <= rcut + d_max
d_max=0D0
do s2=-1,1,2
    do s3=-1,1,2
        dv=a1+dble(s2)*a2+dble(s3)*a3
        d_diag=0.5D0*sqrt(dot_product(dv,dv))
        if (d_diag>d_max) d_max=d_diag
    end do
end do
rcutL=rcut+d_max
rcutL2=rcutL*rcutL
nr1=ceiling(rcut/hperp(1)+0.5D0)
nr2=ceiling(rcut/hperp(2)+0.5D0)
nr3=ceiling(rcut/hperp(3)+0.5D0)

nL=0
do n1=-nr1,nr1
    do n2=-nr2,nr2
        do n3=-nr3,nr3
            dv=dble(n1)*a1+dble(n2)*a2+dble(n3)*a3
            if (dot_product(dv,dv)<=rcutL2) nL=nL+1
        end do
    end do
end do
allocate(Lvec(3,nL))
iL=0
do n1=-nr1,nr1
    do n2=-nr2,nr2
        do n3=-nr3,nr3
            dv=dble(n1)*a1+dble(n2)*a2+dble(n3)*a3
            if (dot_product(dv,dv)<=rcutL2) then
                iL=iL+1
                Lvec(:,iL)=dv
            end if
        end do
    end do
end do

!Half-space reciprocal lattice vectors
kcut2=kcut*kcut
nk1=ceiling(na1*kcut/twopi)
nk2=ceiling(na2*kcut/twopi)
nk3=ceiling(na3*kcut/twopi)
nk=0
do m1=-nk1,nk1
    do m2=-nk2,nk2
        do m3=-nk3,nk3
            if (.not.(m1>0.or.(m1==0.and.m2>0).or.(m1==0.and.m2==0.and.m3>0))) cycle
            kv=dble(m1)*b1+dble(m2)*b2+dble(m3)*b3
            k2=dot_product(kv,kv)
            if (k2>0D0.and.k2<=kcut2) nk=nk+1
        end do
    end do
end do
allocate(klist(3,max(1,nk)),wk(max(1,nk)))
ik=0
do m1=-nk1,nk1
    do m2=-nk2,nk2
        do m3=-nk3,nk3
            if (.not.(m1>0.or.(m1==0.and.m2>0).or.(m1==0.and.m2==0.and.m3>0))) cycle
            kv=dble(m1)*b1+dble(m2)*b2+dble(m3)*b3
            k2=dot_product(kv,kv)
            if (k2>0D0.and.k2<=kcut2) then
                ik=ik+1
                klist(:,ik)=kv
                wk(ik)=(8D0*pi/vol)*exp(-k2/(4D0*alpha*alpha))/k2
            end if
        end do
    end do
end do
end subroutine


!!---- Select valid periodic fitting points on the grid (Sphere sampling or CP2K Slab sampling)
!! Uses CP2K PW-grid stride convention: modulo(i_0based - N/2, stride) == 0, which reproduces CP2K's
!! exact fitting point set for stride=2 2 2 and selects all grid points for stride=1 1 1.
subroutine repeat_select_points(natm,xyz_bohr,cellv,Hinv,orgvec,stride,&
    isampmode,rmin_atm,rmax_atm,use_rmax,&
    nslab,maxslabreg,slab_natm,slab_atms,slab_dir,slab_rmin,slab_rmax,slab_len,&
    ws_shifts,nws,pot_scale,nfitpt,fit_xyz,fit_qm)
use defvar
use iso_fortran_env,only:int8
implicit none
integer,intent(in) :: natm,stride(3),isampmode,nslab,maxslabreg,nws
integer,intent(in) :: slab_natm(maxslabreg),slab_atms(natm,maxslabreg),slab_dir(maxslabreg)
real*8,intent(in) :: xyz_bohr(3,natm),cellv(3,3),Hinv(3,3),orgvec(3)
real*8,intent(in) :: rmin_atm(natm),rmax_atm(natm),pot_scale
real*8,intent(in) :: slab_rmin(maxslabreg),slab_rmax(maxslabreg),slab_len(maxslabreg)
real*8,intent(in) :: ws_shifts(3,nws)
logical,intent(in) :: use_rmax
integer,intent(out) :: nfitpt
real*8,allocatable,intent(out) :: fit_xyz(:,:),fit_qm(:)

real*8,parameter :: delta_tol=1D-13
real*8 :: a1(3),a2(3),a3(3),satm(3,natm),rmin2(natm),rmax2(natm)
real*8 :: rg(3),sp(3),ds(3),d0(3),dv(3),dmin_vec(3),dist2,d2min,slen,sr1,sr2,rcyl2
integer :: nx_s,ny_s,nz_s,ix,iy,iz,is,js,ks,m,iws,ireg,im,iatm,idir,ipt
integer,allocatable :: ix_list(:),iy_list(:),iz_list(:)
integer(int8),allocatable :: keep(:,:,:)
logical :: in_rmin,in_rmax,in_slab,in_reg

a1=cellv(:,1); a2=cellv(:,2); a3=cellv(:,3)
do m=1,natm
    satm(:,m)=matmul(Hinv,xyz_bohr(:,m))
    if (rmin_atm(m)>0D0) then
        rmin2(m)=(rmin_atm(m)+delta_tol)**2
    else
        rmin2(m)=-1D0
    end if
    if (use_rmax) then
        rmax2(m)=max(0D0,rmax_atm(m)-delta_tol)**2
    else
        rmax2(m)=0D0
    end if
end do

!Build strided 1-based index lists using exact CP2K PW-grid stride rule
nx_s=0
do ix=1,nx
    if (modulo(ix-1-nx/2,stride(1))==0) nx_s=nx_s+1
end do
ny_s=0
do iy=1,ny
    if (modulo(iy-1-ny/2,stride(2))==0) ny_s=ny_s+1
end do
nz_s=0
do iz=1,nz
    if (modulo(iz-1-nz/2,stride(3))==0) nz_s=nz_s+1
end do

allocate(ix_list(nx_s),iy_list(ny_s),iz_list(nz_s))
is=0
do ix=1,nx
    if (modulo(ix-1-nx/2,stride(1))==0) then
        is=is+1; ix_list(is)=ix
    end if
end do
js=0
do iy=1,ny
    if (modulo(iy-1-ny/2,stride(2))==0) then
        js=js+1; iy_list(js)=iy
    end if
end do
ks=0
do iz=1,nz
    if (modulo(iz-1-nz/2,stride(3))==0) then
        ks=ks+1; iz_list(ks)=iz
    end if
end do

allocate(keep(nx_s,ny_s,nz_s))
keep=0_int8

!$OMP parallel do schedule(dynamic) collapse(2) num_threads(nthreads) &
!$OMP shared(keep,ix_list,iy_list,iz_list,nx_s,ny_s,nz_s,orgvec,gridv1,gridv2,gridv3,Hinv,satm,a1,a2,a3,&
!$OMP        ws_shifts,nws,natm,isampmode,rmin2,rmax2,use_rmax,nslab,slab_natm,slab_atms,slab_dir,&
!$OMP        slab_rmin,slab_rmax,slab_len) &
!$OMP private(is,js,ks,ix,iy,iz,rg,sp,m,ds,d0,iws,dv,dist2,d2min,dmin_vec,in_rmin,in_rmax,in_slab,in_reg,&
!$OMP         ireg,im,iatm,idir,sr1,sr2,slen,rcyl2)
do ks=1,nz_s
    do js=1,ny_s
        iz=iz_list(ks)
        iy=iy_list(js)
        do is=1,nx_s
            ix=ix_list(is)
            rg=orgvec+dble(ix-1)*gridv1+dble(iy-1)*gridv2+dble(iz-1)*gridv3
            sp=matmul(Hinv,rg)

            if (isampmode==1) then
                !Sphere sampling
                in_rmin=.false.
                in_rmax=(.not.use_rmax)
                do m=1,natm
                    ds=sp-satm(:,m)
                    ds=ds-anint(ds)
                    d0=ds(1)*a1+ds(2)*a2+ds(3)*a3
                    d2min=dot_product(d0,d0)
                    if (d2min<rmin2(m)) then
                        in_rmin=.true.
                        exit
                    end if
                    do iws=2,nws
                        dv=d0+ws_shifts(:,iws)
                        dist2=dot_product(dv,dv)
                        if (dist2<d2min) then
                            d2min=dist2
                            if (d2min<rmin2(m)) then
                                in_rmin=.true.
                                exit
                            end if
                        end if
                    end do
                    if (in_rmin) exit
                    if (use_rmax.and.(.not.in_rmax)) then
                        if (d2min<=rmax2(m)) in_rmax=.true.
                    end if
                end do
                if ((.not.in_rmin).and.in_rmax) keep(is,js,ks)=1_int8
            else
                !Slab sampling (CP2K &SLAB_SAMPLING convention + surface clearance safeguard)
                in_slab=.false.
                do ireg=1,nslab
                    idir=slab_dir(ireg)
                    sr1=slab_rmin(ireg)+delta_tol
                    sr2=slab_rmax(ireg)-delta_tol
                    slen=slab_len(ireg)-delta_tol
                    in_reg=.false.
                    do im=1,slab_natm(ireg)
                        iatm=slab_atms(im,ireg)
                        !vec from atom to grid for +X/+Y/+Z; reversed for -X/-Y/-Z
                        if (idir==1.or.idir==3.or.idir==5) then
                            ds=sp-satm(:,iatm)
                        else
                            ds=satm(:,iatm)-sp
                        end if
                        ds=ds-anint(ds)
                        d0=ds(1)*a1+ds(2)*a2+ds(3)*a3
                        dmin_vec=d0
                        d2min=dot_product(d0,d0)
                        do iws=2,nws
                            dv=d0+ws_shifts(:,iws)
                            dist2=dot_product(dv,dv)
                            if (dist2<d2min) then
                                d2min=dist2
                                dmin_vec=dv
                            end if
                        end do
                        if (idir==1.or.idir==2) then
                            if (dmin_vec(1)>sr1.and.dmin_vec(1)<sr2.and.&
                                abs(dmin_vec(2))<slen.and.abs(dmin_vec(3))<slen) then
                                in_reg=.true.; exit
                            end if
                        else if (idir==3.or.idir==4) then
                            if (dmin_vec(2)>sr1.and.dmin_vec(2)<sr2.and.&
                                abs(dmin_vec(1))<slen.and.abs(dmin_vec(3))<slen) then
                                in_reg=.true.; exit
                            end if
                        else
                            if (dmin_vec(3)>sr1.and.dmin_vec(3)<sr2.and.&
                                abs(dmin_vec(1))<slen.and.abs(dmin_vec(2))<slen) then
                                in_reg=.true.; exit
                            end if
                        end if
                    end do
                    if (in_reg) then
                        !Safeguard: exclude points inside atomic vdW core OR within r_min clearance of any atom
                        !(prevents subsurface/recessed atom boxes from leaking close to outer surface atoms)
                        rcyl2=min(slen,sr1)**2
                        in_rmin=.false.
                        do m=1,natm
                            ds=sp-satm(:,m)
                            ds=ds-anint(ds)
                            d0=ds(1)*a1+ds(2)*a2+ds(3)*a3
                            dmin_vec=d0
                            d2min=dot_product(d0,d0)
                            do iws=2,nws
                                dv=d0+ws_shifts(:,iws)
                                dist2=dot_product(dv,dv)
                                if (dist2<d2min) then
                                    d2min=dist2
                                    dmin_vec=dv
                                end if
                            end do
                            if (rmin2(m)>0D0.and.d2min<rmin2(m)) then
                                in_rmin=.true.; exit
                            end if
                            if (idir==1.or.idir==2) then
                                if (abs(dmin_vec(1))<sr1.and.(dmin_vec(2)**2+dmin_vec(3)**2)<rcyl2) then
                                    in_rmin=.true.; exit
                                end if
                            else if (idir==3.or.idir==4) then
                                if (abs(dmin_vec(2))<sr1.and.(dmin_vec(1)**2+dmin_vec(3)**2)<rcyl2) then
                                    in_rmin=.true.; exit
                                end if
                            else
                                if (abs(dmin_vec(3))<sr1.and.(dmin_vec(1)**2+dmin_vec(2)**2)<rcyl2) then
                                    in_rmin=.true.; exit
                                end if
                            end if
                        end do
                        if (.not.in_rmin) then
                            in_slab=.true.; exit
                        end if
                    end if
                end do
                if (in_slab) keep(is,js,ks)=1_int8
            end if
        end do
    end do
end do
!$OMP end parallel do

nfitpt=0
do ks=1,nz_s
    do js=1,ny_s
        do is=1,nx_s
            if (keep(is,js,ks)==1_int8) nfitpt=nfitpt+1
        end do
    end do
end do

allocate(fit_xyz(3,max(1,nfitpt)),fit_qm(max(1,nfitpt)))
ipt=0
do is=1,nx_s
    ix=ix_list(is)
    do js=1,ny_s
        iy=iy_list(js)
        do ks=1,nz_s
            if (keep(is,js,ks)==1_int8) then
                iz=iz_list(ks)
                ipt=ipt+1
                fit_xyz(:,ipt)=orgvec+dble(ix-1)*gridv1+dble(iy-1)*gridv2+dble(iz-1)*gridv3
                fit_qm(ipt)=cubmat(ix,iy,iz)*pot_scale
            end if
        end do
    end do
end do

deallocate(ix_list,iy_list,iz_list,keep)
end subroutine


!!---- Chunked OpenMP + BLAS-3 assembly of centered REPEAT normal matrix A_base and RHS B_base
!! Uses Chan's parallel block covariance update for single-pass, cancellation-free, low-memory assembly.
subroutine repeat_assemble_system(natm,xyz_bohr,cellv,Hinv,vol,alpha,rcut,&
    Lvec,nL,klist,wk,nk,npt,fit_xyz,fit_qm,A_base,B_base,mean_phi,mean_qm)
use defvar
use util
implicit none
integer,intent(in) :: natm,nL,nk,npt
real*8,intent(in) :: xyz_bohr(3,natm),cellv(3,3),Hinv(3,3),vol,alpha,rcut
real*8,intent(in) :: Lvec(3,nL),klist(3,max(1,nk)),wk(max(1,nk))
real*8,intent(in) :: fit_xyz(3,npt),fit_qm(npt)
real*8,intent(out) :: A_base(natm,natm),B_base(natm),mean_phi(natm),mean_qm

real*8,parameter :: pi_loc=3.14159265358979323846D0
integer,parameter :: nblk_max=4096
real*8 :: a1(3),a2(3),a3(3),satm(3,natm),rcut2,bg_const
real*8 :: sp(3),ds(3),d0(3),dv(3),r2,rr,val,kr,fac,sum_qmc_blk
real*8,allocatable :: qm_c(:),Catm(:,:),Cpt(:,:),Phi_blk(:,:),mean_blk(:),delta_m(:)
integer :: nblk,ibeg,iend,m,ip,ig,j,i,iL,ik,n_acc,nchunks,ichunk

a1=cellv(:,1); a2=cellv(:,2); a3=cellv(:,3)
rcut2=rcut*rcut
bg_const=pi_loc/(alpha*alpha*vol)

do j=1,natm
    satm(:,j)=matmul(Hinv,xyz_bohr(:,j))
end do

mean_qm=sum(fit_qm(1:npt))/dble(npt)
allocate(qm_c(npt))
qm_c(1:npt)=fit_qm(1:npt)-mean_qm

!Precompute atom reciprocal trig table: Catm(1:nk,j)=wk*cos(k.r_j), Catm(nk+1:2*nk,j)=wk*sin(k.r_j)
if (nk>0) then
    allocate(Catm(2*nk,natm))
    do j=1,natm
        do ik=1,nk
            kr=klist(1,ik)*xyz_bohr(1,j)+klist(2,ik)*xyz_bohr(2,j)+klist(3,ik)*xyz_bohr(3,j)
            Catm(ik,j)=wk(ik)*cos(kr)
            Catm(nk+ik,j)=wk(ik)*sin(kr)
        end do
    end do
end if

nblk=min(nblk_max,npt)
allocate(Phi_blk(nblk,natm),mean_blk(natm),delta_m(natm))
allocate(Cpt(nblk,max(1,2*nk)))

A_base=0D0
B_base=0D0
mean_phi=0D0
n_acc=0
nchunks=(npt+nblk-1)/nblk
ichunk=0

do ibeg=1,npt,nblk
    iend=min(ibeg+nblk-1,npt)
    m=iend-ibeg+1
    ichunk=ichunk+1

    !Step 1: Compute real-space Ewald term and grid-point reciprocal trig table in parallel
    !$OMP parallel do schedule(static) num_threads(nthreads) &
    !$OMP shared(Phi_blk,Cpt,fit_xyz,Hinv,satm,a1,a2,a3,Lvec,nL,klist,nk,natm,rcut2,alpha,bg_const,ibeg,m) &
    !$OMP private(ip,ig,sp,j,ds,d0,val,iL,dv,r2,rr,ik,kr)
    do ip=1,m
        ig=ibeg+ip-1
        sp=matmul(Hinv,fit_xyz(:,ig))
        do j=1,natm
            ds=sp-satm(:,j)
            ds=ds-anint(ds)
            d0=ds(1)*a1+ds(2)*a2+ds(3)*a3
            val=-bg_const
            do iL=1,nL
                dv=d0+Lvec(:,iL)
                r2=dv(1)*dv(1)+dv(2)*dv(2)+dv(3)*dv(3)
                if (r2<=rcut2.and.r2>1D-14) then
                    rr=sqrt(r2)
                    val=val+erfc(alpha*rr)/rr
                end if
            end do
            Phi_blk(ip,j)=val
        end do
        if (nk>0) then
            do ik=1,nk
                kr=klist(1,ik)*fit_xyz(1,ig)+klist(2,ik)*fit_xyz(2,ig)+klist(3,ik)*fit_xyz(3,ig)
                Cpt(ip,ik)=cos(kr)
                Cpt(ip,nk+ik)=sin(kr)
            end do
        end if
    end do
    !$OMP end parallel do

    !Step 2: Add reciprocal-space potential via BLAS-3 DGEMM
    if (nk>0) then
        call dgemm('N','N',m,natm,2*nk,1D0,Cpt,nblk,Catm,2*nk,1D0,Phi_blk,nblk)
    end if

    !Step 3: Center chunk and accumulate A_base and B_base using Chan's block covariance merge
    do j=1,natm
        mean_blk(j)=sum(Phi_blk(1:m,j))/dble(m)
        Phi_blk(1:m,j)=Phi_blk(1:m,j)-mean_blk(j)
    end do

    call dsyrk('U','T',natm,m,1D0,Phi_blk,nblk,1D0,A_base,natm)
    call dgemv('T',m,natm,1D0,Phi_blk,nblk,qm_c(ibeg:iend),1,1D0,B_base,1)
    sum_qmc_blk=sum(qm_c(ibeg:iend))
    B_base(1:natm)=B_base(1:natm)+sum_qmc_blk*mean_blk(1:natm)

    if (n_acc>0) then
        delta_m=mean_blk-mean_phi
        fac=(dble(n_acc)*dble(m))/dble(n_acc+m)
        do j=1,natm
            do i=1,j
                A_base(i,j)=A_base(i,j)+fac*delta_m(i)*delta_m(j)
            end do
        end do
        mean_phi=(dble(n_acc)*mean_phi+dble(m)*mean_blk)/dble(n_acc+m)
    else
        mean_phi=mean_blk
    end if
    n_acc=n_acc+m

    if (nchunks>2) call showprog(ichunk,nchunks)
end do

!Fill symmetric lower triangle of A_base
do j=1,natm
    do i=j+1,natm
        A_base(i,j)=A_base(j,i)
    end do
end do

deallocate(qm_c,Phi_blk,mean_blk,delta_m,Cpt)
if (nk>0) deallocate(Catm)
end subroutine


!!---- Solve REPEAT constrained/restrained linear system (with equivalence contraction and optional hyperbolic RESP loop)
subroutine repeat_solve_charges(natm,eleidx,rest_scale,A_base,B_base,qtot,&
    iresttype,iqeq_wmode,qeq_a,qeq_w,chiparm_qeq,Jparm_qeq,&
    harm_strength,harm_target,iharm_scope,hyper_a,hyper_b,max_resp_iter,resp_conv,&
    neqvlist,eqvlistlen,eqvlist,nchgcons,maxchgcons,chgconsnatm,chgconsatm,chgconsval,&
    atmchg,niter_used,ierr)
use defvar
implicit none
integer,intent(in) :: natm,eleidx(natm),iresttype,iqeq_wmode,iharm_scope,max_resp_iter
integer,intent(in) :: neqvlist,eqvlistlen(natm),eqvlist(natm,natm)
integer,intent(in) :: nchgcons,maxchgcons,chgconsnatm(maxchgcons),chgconsatm(natm,maxchgcons)
real*8,intent(in) :: rest_scale,A_base(natm,natm),B_base(natm),qtot,qeq_a,qeq_w
real*8,intent(in) :: chiparm_qeq(nelesupp),Jparm_qeq(nelesupp)
real*8,intent(in) :: harm_strength,harm_target,hyper_a,hyper_b,resp_conv,chgconsval(maxchgcons)
real*8,intent(out) :: atmchg(natm)
integer,intent(out) :: niter_used,ierr

real*8,allocatable :: Amat(:,:),Amat_bk(:,:),Bvec(:),Amat_tmp(:,:),Amateqv(:,:),Bveceqv(:)
real*8 :: q_old(natm),deltamax,chi_au,J_au,k_eff
integer,allocatable :: ipiv(:)
integer :: matdim,matdimeqv,i,j,icons,idx,iatm,ieqv,irow,icol,iter,nmaxiter,info,iele

ierr=0
niter_used=1
atmchg=0D0

matdim=natm+1+nchgcons
matdimeqv=neqvlist+1+nchgcons
allocate(Amat(matdim,matdim),Amat_bk(matdim,matdim),Bvec(matdim))
allocate(Amat_tmp(matdimeqv,matdim),Amateqv(matdimeqv,matdimeqv),Bveceqv(matdimeqv),ipiv(matdimeqv))

Amat_bk=0D0
Bvec=0D0
Amat_bk(1:natm,1:natm)=A_base(1:natm,1:natm)
Bvec(1:natm)=B_base(1:natm)

!Apply non-iterative restraints (scaled by rest_scale = dV_0 / dV_eff for continuum volume-integral normalization)
if (iresttype==1) then
    !Campana 2009 Eq. (11) & (13) QEq-based restraint
    do i=1,natm
        iele=eleidx(i)
        chi_au=chiparm_qeq(iele)/au2eV
        J_au=Jparm_qeq(iele)/au2eV
        if (iqeq_wmode==1) then
            !w_j = 2*a / J_j^00 -> diag += rest_scale * a, rhs -= rest_scale * a * (chi_j / J_j^00)
            Amat_bk(i,i)=Amat_bk(i,i)+rest_scale*qeq_a
            Bvec(i)=Bvec(i)-rest_scale*qeq_a*(chi_au/J_au)
        else
            !Uniform w (a.u.): diag += rest_scale * 0.5*w*J_j^00, rhs -= rest_scale * 0.5*w*chi_j
            Amat_bk(i,i)=Amat_bk(i,i)+rest_scale*0.5D0*qeq_w*J_au
            Bvec(i)=Bvec(i)-rest_scale*0.5D0*qeq_w*chi_au
        end if
    end do
else if (iresttype==2) then
    !Harmonic restraint: rest_scale * k * sum_j (q_j - q0)^2 added to SSE
    k_eff=rest_scale*harm_strength
    do i=1,natm
        if (iharm_scope==1.and.eleidx(i)==1) cycle
        Amat_bk(i,i)=Amat_bk(i,i)+k_eff
        Bvec(i)=Bvec(i)+k_eff*harm_target
    end do
end if

!Total charge constraint (row/col natm+1)
Amat_bk(natm+1,1:natm)=1D0
Amat_bk(1:natm,natm+1)=1D0
Bvec(natm+1)=qtot

!Extra linear charge constraints
do icons=1,nchgcons
    do idx=1,chgconsnatm(icons)
        iatm=chgconsatm(idx,icons)
        Amat_bk(iatm,natm+1+icons)=1D0
        Amat_bk(natm+1+icons,iatm)=1D0
    end do
    Bvec(natm+1+icons)=chgconsval(icons)
end do

if (iresttype==3.and.hyper_a>0D0) then
    nmaxiter=max_resp_iter
else
    nmaxiter=1
end if

do iter=1,nmaxiter
    q_old=atmchg
    Amat=Amat_bk

    if (iresttype==3.and.hyper_a>0D0) then
        do i=1,natm
            if (eleidx(i)==1) cycle
            Amat(i,i)=Amat_bk(i,i)+rest_scale*hyper_a/sqrt(atmchg(i)*atmchg(i)+hyper_b*hyper_b)
        end do
    end if

    !Contract rows and columns for atom equivalence constraints
    Amat_tmp=0D0
    Amateqv=0D0
    Bveceqv=0D0
    do ieqv=1,neqvlist
        do idx=1,eqvlistlen(ieqv)
            irow=eqvlist(idx,ieqv)
            Amat_tmp(ieqv,:)=Amat_tmp(ieqv,:)+Amat(irow,:)
            Bveceqv(ieqv)=Bveceqv(ieqv)+Bvec(irow)
        end do
    end do
    do idx=1,1+nchgcons
        Amat_tmp(neqvlist+idx,:)=Amat(natm+idx,:)
        Bveceqv(neqvlist+idx)=Bvec(natm+idx)
    end do
    do ieqv=1,neqvlist
        do idx=1,eqvlistlen(ieqv)
            icol=eqvlist(idx,ieqv)
            Amateqv(:,ieqv)=Amateqv(:,ieqv)+Amat_tmp(:,icol)
        end do
    end do
    do idx=1,1+nchgcons
        Amateqv(:,neqvlist+idx)=Amat_tmp(:,natm+idx)
    end do

    call dgesv(matdimeqv,1,Amateqv,matdimeqv,ipiv,Bveceqv,matdimeqv,info)
    if (info/=0) then
        ierr=info
        deallocate(Amat,Amat_bk,Bvec,Amat_tmp,Amateqv,Bveceqv,ipiv)
        return
    end if

    do ieqv=1,neqvlist
        do idx=1,eqvlistlen(ieqv)
            atmchg(eqvlist(idx,ieqv))=Bveceqv(ieqv)
        end do
    end do
    niter_used=iter

    if (nmaxiter>1) then
        deltamax=maxval(abs(atmchg-q_old))
        write(*,"(' Iter:',i4,'   Max charge variation:',f14.10)") iter,deltamax
        if (deltamax<resp_conv) exit
    end if
end do

deallocate(Amat,Amat_bk,Bvec,Amat_tmp,Amateqv,Bveceqv,ipiv)
end subroutine


!!---- Evaluate exact periodic point-charge potential and REPEAT fitting error metrics
!! Uses larger optimal Ewald alpha for large natm (since reciprocal space is collapsed via structure factors
!! to O(nk) per point while real space scales as O(natm*nL)), plus chunked OpenMP with live progress bar.
subroutine repeat_eval_fit_stats(natm,xyz_bohr,cellv,Hinv,vol,alpha,rcut,&
    Lvec,nL,klist,wk,nk,npt,fit_xyz,fit_qm,atmchg,mean_phi,mean_qm,&
    delta_phi,rmse,rrms_raw,rrms_cen,max_err,fit_pot)
use defvar
use util
implicit none
integer,intent(in) :: natm,nL,nk,npt
real*8,intent(in) :: xyz_bohr(3,natm),cellv(3,3),Hinv(3,3),vol,alpha,rcut
real*8,intent(in) :: Lvec(3,nL),klist(3,max(1,nk)),wk(max(1,nk))
real*8,intent(in) :: fit_xyz(3,npt),fit_qm(npt),atmchg(natm),mean_phi(natm),mean_qm
real*8,intent(out) :: delta_phi,rmse,rrms_raw,rrms_cen,max_err,fit_pot(npt)

real*8,parameter :: pi_loc=3.14159265358979323846D0
real*8,parameter :: twopi_loc=6.28318530717958647692D0
real*8,parameter :: ewald_p=5.5D0
integer,parameter :: nblk_max=4096
real*8 :: a1(3),a2(3),a3(3),b1(3),b2(3),b3(3),hperp(3),satm(3,natm)
real*8 :: alpha_ev,rcut_ev,rcut2_ev,kcut_ev,kcut2_ev,ascale,bg_qtot
real*8 :: na1,na2,na3,d_max,d_diag,rcutL,rcutL2,kv(3),k2
real*8 :: sp(3),ds(3),d0(3),dv(3),r2,rr,val,kr,err_i
real*8 :: ss_err,ss_qm_raw,ss_qm_cen,diff_i
real*8,allocatable :: Lvec_ev(:,:),klist_ev(:,:),wk_ev(:),c_rec(:),s_rec(:)
integer :: nL_ev,nk_ev,nr1,nr2,nr3,nk1,nk2,nk3,n1,n2,n3,m1,m2,m3,s2,s3
integer :: ip,j,iL,ik,nblk,ibeg,iend,nchunks,ichunk

a1=cellv(:,1); a2=cellv(:,2); a3=cellv(:,3)
do j=1,natm
    satm(:,j)=matmul(Hinv,xyz_bohr(:,j))
end do

!For larger systems, rebalance Ewald split toward reciprocal space (exact to ~12 digits, much faster real-space sum)
ascale=1D0
if (natm>16) ascale=min(2.4D0,(0.4D0*dble(natm))**(1D0/6D0))

if (ascale>1.05D0) then
    alpha_ev=alpha*ascale
    rcut_ev=ewald_p/alpha_ev
    kcut_ev=2D0*ewald_p*alpha_ev
    b1=twopi_loc*Hinv(1,:)
    b2=twopi_loc*Hinv(2,:)
    b3=twopi_loc*Hinv(3,:)
    hperp(1)=twopi_loc/sqrt(dot_product(b1,b1))
    hperp(2)=twopi_loc/sqrt(dot_product(b2,b2))
    hperp(3)=twopi_loc/sqrt(dot_product(b3,b3))
    na1=sqrt(dot_product(a1,a1))
    na2=sqrt(dot_product(a2,a2))
    na3=sqrt(dot_product(a3,a3))

    d_max=0D0
    do s2=-1,1,2
        do s3=-1,1,2
            dv=a1+dble(s2)*a2+dble(s3)*a3
            d_diag=0.5D0*sqrt(dot_product(dv,dv))
            if (d_diag>d_max) d_max=d_diag
        end do
    end do
    rcutL=rcut_ev+d_max
    rcutL2=rcutL*rcutL
    nr1=ceiling(rcut_ev/hperp(1)+0.5D0)
    nr2=ceiling(rcut_ev/hperp(2)+0.5D0)
    nr3=ceiling(rcut_ev/hperp(3)+0.5D0)
    nL_ev=0
    do n1=-nr1,nr1
        do n2=-nr2,nr2
            do n3=-nr3,nr3
                dv=dble(n1)*a1+dble(n2)*a2+dble(n3)*a3
                if (dot_product(dv,dv)<=rcutL2) nL_ev=nL_ev+1
            end do
        end do
    end do
    allocate(Lvec_ev(3,nL_ev))
    iL=0
    do n1=-nr1,nr1
        do n2=-nr2,nr2
            do n3=-nr3,nr3
                dv=dble(n1)*a1+dble(n2)*a2+dble(n3)*a3
                if (dot_product(dv,dv)<=rcutL2) then
                    iL=iL+1
                    Lvec_ev(:,iL)=dv
                end if
            end do
        end do
    end do

    kcut2_ev=kcut_ev*kcut_ev
    nk1=ceiling(na1*kcut_ev/twopi_loc)
    nk2=ceiling(na2*kcut_ev/twopi_loc)
    nk3=ceiling(na3*kcut_ev/twopi_loc)
    nk_ev=0
    do m1=-nk1,nk1
        do m2=-nk2,nk2
            do m3=-nk3,nk3
                if (.not.(m1>0.or.(m1==0.and.m2>0).or.(m1==0.and.m2==0.and.m3>0))) cycle
                kv=dble(m1)*b1+dble(m2)*b2+dble(m3)*b3
                k2=dot_product(kv,kv)
                if (k2>0D0.and.k2<=kcut2_ev) nk_ev=nk_ev+1
            end do
        end do
    end do
    allocate(klist_ev(3,max(1,nk_ev)),wk_ev(max(1,nk_ev)))
    ik=0
    do m1=-nk1,nk1
        do m2=-nk2,nk2
            do m3=-nk3,nk3
                if (.not.(m1>0.or.(m1==0.and.m2>0).or.(m1==0.and.m2==0.and.m3>0))) cycle
                kv=dble(m1)*b1+dble(m2)*b2+dble(m3)*b3
                k2=dot_product(kv,kv)
                if (k2>0D0.and.k2<=kcut2_ev) then
                    ik=ik+1
                    klist_ev(:,ik)=kv
                    wk_ev(ik)=(8D0*pi_loc/vol)*exp(-k2/(4D0*alpha_ev*alpha_ev))/k2
                end if
            end do
        end do
    end do
else
    alpha_ev=alpha
    rcut_ev=rcut
    nL_ev=nL
    nk_ev=nk
    allocate(Lvec_ev(3,nL_ev),klist_ev(3,max(1,nk_ev)),wk_ev(max(1,nk_ev)))
    Lvec_ev=Lvec
    if (nk_ev>0) then
        klist_ev(:,1:nk_ev)=klist(:,1:nk_ev)
        wk_ev(1:nk_ev)=wk(1:nk_ev)
    end if
end if

rcut2_ev=rcut_ev*rcut_ev
bg_qtot=sum(atmchg)*pi_loc/(alpha_ev*alpha_ev*vol)

!Collapse atom structure factors in reciprocal space: O(natm * nk_ev) once, then O(nk_ev) per point!
allocate(c_rec(max(1,nk_ev)),s_rec(max(1,nk_ev)))
c_rec=0D0
s_rec=0D0
if (nk_ev>0) then
    do j=1,natm
        if (atmchg(j)==0D0) cycle
        do ik=1,nk_ev
            kr=klist_ev(1,ik)*xyz_bohr(1,j)+klist_ev(2,ik)*xyz_bohr(2,j)+klist_ev(3,ik)*xyz_bohr(3,j)
            c_rec(ik)=c_rec(ik)+atmchg(j)*wk_ev(ik)*cos(kr)
            s_rec(ik)=s_rec(ik)+atmchg(j)*wk_ev(ik)*sin(kr)
        end do
    end do
end if

delta_phi=mean_qm-dot_product(atmchg,mean_phi)

ss_err=0D0
ss_qm_raw=0D0
ss_qm_cen=0D0
max_err=0D0

nblk=min(nblk_max,npt)
nchunks=(npt+nblk-1)/nblk
ichunk=0

do ibeg=1,npt,nblk
    iend=min(ibeg+nblk-1,npt)
    ichunk=ichunk+1

    !$OMP parallel do schedule(static) num_threads(nthreads) &
    !$OMP shared(fit_pot,fit_xyz,fit_qm,Hinv,satm,a1,a2,a3,Lvec_ev,nL_ev,klist_ev,c_rec,s_rec,nk_ev,natm,&
    !$OMP        atmchg,rcut2_ev,alpha_ev,bg_qtot,delta_phi,mean_qm,ibeg,iend) &
    !$OMP private(ip,sp,val,j,ds,d0,iL,dv,r2,rr,ik,kr,diff_i,err_i) &
    !$OMP reduction(+:ss_err,ss_qm_raw,ss_qm_cen) reduction(max:max_err)
    do ip=ibeg,iend
        sp=matmul(Hinv,fit_xyz(:,ip))
        val=-bg_qtot
        do j=1,natm
            if (atmchg(j)==0D0) cycle
            ds=sp-satm(:,j)
            ds=ds-anint(ds)
            d0=ds(1)*a1+ds(2)*a2+ds(3)*a3
            do iL=1,nL_ev
                dv=d0+Lvec_ev(:,iL)
                r2=dv(1)*dv(1)+dv(2)*dv(2)+dv(3)*dv(3)
                if (r2<=rcut2_ev.and.r2>1D-14) then
                    rr=sqrt(r2)
                    val=val+atmchg(j)*erfc(alpha_ev*rr)/rr
                end if
            end do
        end do
        if (nk_ev>0) then
            do ik=1,nk_ev
                kr=klist_ev(1,ik)*fit_xyz(1,ip)+klist_ev(2,ik)*fit_xyz(2,ip)+klist_ev(3,ik)*fit_xyz(3,ip)
                val=val+c_rec(ik)*cos(kr)+s_rec(ik)*sin(kr)
            end do
        end if
        fit_pot(ip)=val
        diff_i=fit_qm(ip)-(val+delta_phi)
        err_i=abs(diff_i)
        ss_err=ss_err+diff_i*diff_i
        ss_qm_raw=ss_qm_raw+fit_qm(ip)*fit_qm(ip)
        ss_qm_cen=ss_qm_cen+(fit_qm(ip)-mean_qm)*(fit_qm(ip)-mean_qm)
        if (err_i>max_err) max_err=err_i
    end do
    !$OMP end parallel do

    if (nchunks>2) call showprog(ichunk,nchunks)
end do

rmse=sqrt(ss_err/dble(npt))
if (ss_qm_raw>1D-30) then
    rrms_raw=sqrt(ss_err/ss_qm_raw)
else
    rrms_raw=0D0
end if
if (ss_qm_cen>1D-30) then
    rrms_cen=sqrt(ss_err/ss_qm_cen)
else
    rrms_cen=0D0
end if

deallocate(Lvec_ev,klist_ev,wk_ev,c_rec,s_rec)
end subroutine
