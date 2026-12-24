!-------- Main interface of various energy decomposition analyses
subroutine EDA_main
use defvar
implicit real*8 (a-h,o-z)
do while(.true.)
	write(*,*)
	write(*,*) "           ============ Energy decomposition analysis ============ "
	write(*,*) "0 Return"
	write(*,*) "1 Energy decomposition analysis based on molecular forcefield (EDA-FF)"
	write(*,*) "2 Shubin Liu's energy decomposition analysis (Gaussian is needed)"
	write(*,*) "3 sobEDA and sobEDAw energy decomposition analyses (J. Phys. Chem. A, 127, 7023 (2023))"
    write(*,*) "4 Analysis of atomic contribution to dispersion energy"
    write(*,*) "5 Mayer's chemical energy component analysis (PCCP, 14, 337 (2012))"
! 		write(*,*) "2 Mayer energy decomposition analysis"
! 		write(*,*) "3 Fuzzy space based energy decomposition analysis"
	read(*,*) infuncsel2
	if (infuncsel2==0) then
		return
	else if (infuncsel2==1) then
		call EDA_forcefield
	else if (infuncsel2==2) then	
		call EDA_SBL
	else if (infuncsel2==3) then
		write(*,"(a)") " This kind of analysis needs using shell script. Please check detailed sobEDA/sobEDAw tutorial: http://sobereva.com/soft/sobEDA_tutorial.zip"
        write(*,*) "Also see original paper: J. Phys. Chem. A, 127, 7023 (2023) DOI: 10.1021/acs.jpca.3c04374"
        write(*,*) "Press ENTER to return"
		read(*,*)
    else if (infuncsel2==4) then
		call atomdispcontri
	else if (infuncsel2==5) then
		call EDA_Mayer
	end if
end do
end subroutine








!==============================================================================
!==== Energy decomposition analysis based on molecular forcefield (EDA-FF) ====
!==============================================================================

!------ Module for EDA-FF
module EDA_FF_mod
integer :: ielemode=1,ivdwmode=2
real*8,allocatable :: parmA(:),parmB(:)
end module

subroutine EDA_forcefield
use defvar
use util
use EDA_FF_mod
implicit real*8 (a-h,o-z)
integer :: nfrag=0,ishowatmpair=0,ioutatmpqr=0
character c200tmp*200,c200tmp2*200,c2000tmp*2000
integer,allocatable :: frag(:,:),fragnatm(:)
real*8,allocatable :: elemat(:,:),repmat(:,:),dispmat(:,:),totmat(:,:) !Interfragment interaction matrix of electrostatic, repulsive, dispersion and total interaction
real*8 eleatm(ncenter),repatm(ncenter),dispatm(ncenter),totatm(ncenter)
!vdW parameter of each atom, for UFF they are well depths and vdW distance; For AMBER/GAFF they are well depths and vdW radii
character(len=2) c2tmp,FFtype(ncenter) !Force field atom types, only needed by AMBER and GAFF

if (ifPBC/=0) then
	write(*,*) "Warning: EDA-FF doesn't support periodic system but cell information is available!"
    write(*,"(a)") " If pressing ENTER button, Multiwfn will continue but remove cell information. If you input ""q"", then you will quite from this function"
	read(*,"(a)") c200tmp
    if (c200tmp==" ") then
	    ifPBC=0
    else
		return
    end if
end if

FFtype="?"
if (ifiletype/=4) a%charge=0 !If the input file is not chg or pqr format, assume atomic charges to be zero
allocate(parmA(ncenter),parmB(ncenter))

10 do while(.true.)
	write(*,*)
    write(*,"(a)") " If this analysis is employed in your work, please cite the following paper, which briefly described and employed EDA-FF analysis"
    write(*,"(a)") "   Mat. Sci. Eng. B-Adv., 273, 115425 (2021) DOI: 10.1016/j.mseb.2021.115425"
    write(*,*)
	write(*,*) "---- Energy decomposition analysis based on molecular forcefield (EDA-FF) ----"
	if (ioutatmpqr==1) write(*,*) "-4 Toggle if outputting atom contributions to .pqr files, current: Yes"
	if (ioutatmpqr==0) write(*,*) "-4 Toggle if outputting atom contributions to .pqr files, current: No"
	if (ishowatmpair==1) write(*,*) "-3 Toggle if outputting atom pairwise interactions to interatm.txt,current:Yes"
	if (ishowatmpair==0) write(*,*) "-3 Toggle if outputting atom pairwise interactions to interatm.txt, current:No"
	if (ielemode==1) write(*,*) "-2 Select model for electrostatic interaction, current: 1/r"
	if (ielemode==2) write(*,*) "-2 Select model for electrostatic interaction, current: 1/r^2"
	if (ivdwmode==1) write(*,*) "-1 Select model for van der Waals interaction, current: UFF"
	if (ivdwmode==2) write(*,*) "-1 Select model for van der Waals interaction, current: AMBER99 & GAFF"
	write(*,*) "0 Return"
	write(*,*) "1 Start analysis"
	if (allocated(frag)) then
		write(*,"(a,i4,a)") " 2 Redefine fragments, current:",nfrag," fragments"
	else
		write(*,"(a)") " 2 Define fragments (undefined currently)"
	end if
	if (ivdwmode==1) then !UFF
		write(*,*) "3 Load atomic charges for current system"
	else !AMBER&GAFF
		write(*,*) "3 Load atomic types and charges for current system"
	end if
	if (ivdwmode==1) then !UFF
		write(*,*) "4 Show current atomic charges"
	else !AMBER&GAFF
		write(*,*) "4 Show current atomic types and charges"
	end if
	read(*,*) isel
	
	if (isel==-4) then
		if (ioutatmpqr==1) then
			ioutatmpqr=0
		else
			ioutatmpqr=1
		end if
	else if (isel==-3) then
		if (ishowatmpair==1) then
			ishowatmpair=0
		else
			ishowatmpair=1
		end if
	else if (isel==-2) then
		write(*,*) "1: 1/r interaction potential"
		write(*,*) "2: 1/r^2 interaction potential"
		read(*,*) ielemode
	else if (isel==-1) then
		write(*,*) "1: UFF van der Waals model"
		write(*,*) "2: AMBER99 & GAFF van der Waals model"
		read(*,*) ivdwmode
		
	else if (isel==0) then
		deallocate(parmA,parmB)
		return
		
	else if (isel==1) then
		if (nfrag==0) then
			write(*,*) "Error: You should use option 2 to define fragments first!"
			write(*,*) "Press ENTER button to continue"
			read(*,*)
			cycle
		end if
		exit
		
	else if (isel==2) then !Define fragments
		if (allocated(frag)) deallocate(frag,fragnatm)
		write(*,*) "How many fragments to be defined? e.g. 3"
		write(*,"(a)") " Note: If you input 0, then fragment definition will be loaded from an external plain text file"
		read(*,*) nfrag
		if (nfrag==0) then
			write(*,*) "Input the file containing fragment definition, e.g. C:\fragdef.txt"
			write(*,"(a)") " Note: If pressing ENTER button directly, fragdef.txt in current folder will be used"
			do while(.true.)
				read(*,"(a)") c200tmp
				if (c200tmp==" ") c200tmp="fragdef.txt"
				inquire(file=c200tmp,exist=alive)
				if (alive) then
					open(10,file=c200tmp,status="old")
					nfrag=0
					do while(.true.)
						read(10,"(a)",iostat=ierror) c200tmp
						if (c200tmp==" ".or.ierror/=0) exit
						nfrag=nfrag+1
					end do
					write(*,"(' There are',i5,' fragments')") nfrag
					allocate(frag(nfrag,ncenter),fragnatm(nfrag))
					rewind(10)
					do ifrag=1,nfrag
						read(10,"(a)") c200tmp
						call str2arr(c200tmp,fragnatm(ifrag),frag(ifrag,:))
						write(*,"(' Atoms in fragment',i3,':')") ifrag
						write(*,"(15i5)") frag(ifrag,1:fragnatm(ifrag))
					end do
					close(10)
					exit
				else
					write(*,*) "Unable to find the file, input again"
				end if
			end do
		else
			allocate(frag(nfrag,ncenter),fragnatm(nfrag))
			do ifrag=1,nfrag
				write(*,"(' Input atomic indices for fragment',i4,', e.g. 1,4,8-12,15')") ifrag
				read(*,"(a)") c2000tmp
				call str2arr(c2000tmp,fragnatm(ifrag),frag(ifrag,:))
			end do
		end if
		
	else if (isel==3) then !Load atomic charges and types
		write(*,*) "Input the path of the file containing list of molecule data"
		write(*,*) "e.g. C:\hanoko\water2_ethanol3.txt"
		write(*,"(a)") " Note: If pressing ENTER button directly, mollist.txt in current folder will be loaded"
		do while(.true.)
			read(*,"(a)") c200tmp
			if (c200tmp==" ") c200tmp="mollist.txt"
			inquire(file=c200tmp,exist=alive)
			if (alive) then
				iatm=0 !Position of the atom in whole system
				open(10,file=c200tmp,status="old")
				do while(.true.) !Read each line of fragment list
					read(10,"(a)",iostat=ierror) c200tmp
					if (c200tmp==" ".or.ierror/=0) exit
					isep=index(trim(c200tmp),' ',back=.true.)
                    if (isep==0) then
                        write(*,*) "Error: You didn't specify number of molecules in the molecular list file!"
                        write(*,*) "Press ENTER button to exit"
                        read(*,*)
                        stop
                    end if
					read(c200tmp(isep+1:),*) nthisfrag
					c200tmp=c200tmp(:isep-1)
					inquire(file=c200tmp,exist=alive)
					if (.not.alive) then
						write(*,"(' Error: Unable to find ',a,', which was specified in the loaded molecular list file')") trim(c200tmp)
						write(*,*) "Press ENTER button to return"
						read(*,*)
						close(10)
						goto 10
					end if
					if (ivdwmode==1) then !UFF
						write(*,"(' Loading atomic charges from ',a,' ...')") trim(c200tmp)
					else !AMBER99 & GAFF
						write(*,"(' Loading atomic charges and types from ',a,' ...')") trim(c200tmp)
					end if
					open(11,file=c200tmp,status="old")
					!Test how many atoms in this fragment .chg file
					natmthis=0
					do while(.true.)
						read(11,*,iostat=ierror) c200tmp2
						if (c200tmp2==" ".or.ierror/=0) exit
						natmthis=natmthis+1
					end do
					!Fill atom charge with/without atom type of the fragment into current system
					do itime=1,nthisfrag
						rewind(11)
						do jatm=1,natmthis
							iatm=iatm+1
							if (iatm>ncenter) then
								write(*,"(a)") " Error: The index of the atom to be loaded exceeded actual number of atoms in the whole system! &
								&Please carefully check your molecular list and molecule type file"
								write(*,*) "Press ENTER button to cancel loading"
								read(*,*)
								goto 10
							end if
							if (ivdwmode==1) then !UFF
								read(11,*,iostat=ierror) a(iatm)%charge
							else !AMBER99 & GAFF
								read(11,*,iostat=ierror) FFtype(iatm),a(iatm)%charge
							end if
							if (ierror/=0) then
								write(*,"(a,i5,a)") " Error encountered while loading atom",jatm," in this file!"
								write(*,*) "Press ENTER button to cancel loading"
								read(*,*)
								goto 10
							end if
						end do
					end do
					close(11)
				end do
				close(10)
				exit
			else
				write(*,*) "Unable to find the file, input again"
			end if
		end do
		write(*,*) "Loading finished!"
		if (iatm/=ncenter) write(*,"(' Warning: Only',i5,' atomic charges have been loaded, however there are',i5,' atoms in current system!')") iatm,ncenter
		
	else if (isel==4) then !Show current atomic charges and types
		if (allocated(frag)) then
			do ifrag=1,nfrag
				write(*,"(' *** Fragment',i4,':')") ifrag
				do idx=1,fragnatm(ifrag)
					iatm=frag(ifrag,idx)
					if (ivdwmode==1) then
						c2tmp="UF"
					else
						c2tmp=FFtype(iatm)
					end if
					write(*,"(' Atom:',i5,'(',a,')    Charge:',f12.6,'    Type: ',a)") iatm,ind2name(a(iatm)%index),a(iatm)%charge,c2tmp
				end do
			end do
		else
			write(*,*) "No fragment has been defined!"
			do iatm=1,ncenter
				if (ivdwmode==1) then
					c2tmp="UF"
				else
					c2tmp=FFtype(iatm)
				end if
				write(*,"(' Atom:',i5,'(',a,')    Charge:',f12.6,'    Type: ',a)") iatm,ind2name(a(iatm)%index),a(iatm)%charge,c2tmp
			end do
		end if
	end if
	
end do

!================== Now start analysis!
allocate(elemat(nfrag,nfrag),repmat(nfrag,nfrag),dispmat(nfrag,nfrag),totmat(nfrag,nfrag))

!! Setup vdW parameters
call setvdWparm(ivdwmode,FFtype,parmA,parmB,istatus)
if (istatus==1) then !Some parameters are missing
	deallocate(elemat,repmat,dispmat,totmat)
	goto 10
end if

!! Evaluate interactions between fragments
elemat=0;repmat=0;dispmat=0
eleatm=0;repatm=0;dispatm=0
do ifrag=1,nfrag
	do jfrag=ifrag+1,nfrag
		do idx=1,fragnatm(ifrag)
			iatm=frag(ifrag,idx)
			do jdx=1,fragnatm(jfrag)
				jatm=frag(jfrag,jdx)
                call calcAAele(iatm,jatm,eleval)
				elemat(ifrag,jfrag)=elemat(ifrag,jfrag)+eleval
                eleatm(iatm)=eleatm(iatm)+eleval
                eleatm(jatm)=eleatm(jatm)+eleval
                call calcAAvdW(iatm,jatm,repval,dispval)
                repmat(ifrag,jfrag)=repmat(ifrag,jfrag)+repval
                dispmat(ifrag,jfrag)=dispmat(ifrag,jfrag)+dispval
                repatm(iatm)=repatm(iatm)+repval
                repatm(jatm)=repatm(jatm)+repval
                dispatm(iatm)=dispatm(iatm)+dispval
                dispatm(jatm)=dispatm(jatm)+dispval
			end do
		end do
		elemat(jfrag,ifrag)=elemat(ifrag,jfrag)
        repmat(jfrag,ifrag)=repmat(ifrag,jfrag)
        dispmat(jfrag,ifrag)=dispmat(ifrag,jfrag)
	end do
end do
eleatm=eleatm/2
repatm=repatm/2
dispatm=dispatm/2
totmat=elemat+repmat+dispmat
totatm=eleatm+repatm+dispatm

!! Final stage: Output result
write(*,*) "Note: All energies shown below are in kJ/mol!"

!Output interatomic total interaction energies
if (ishowatmpair==1) then
	open(10,file="interatm.txt",status="replace")
	write(10,*) "Note: All energies shown below are in kJ/mol!"
	do ifrag=1,nfrag
		do jfrag=ifrag+1,nfrag
			write(10,"(/,' ******* Between fragment',i4,' and fragment',i4,':')") ifrag,jfrag
			write(10,*) " Atom_i  Atom_j  Dist(Ang) Electrostatic   Repulsive    Dispersion     Total"
			do idx=1,fragnatm(ifrag)
				iatm=frag(ifrag,idx)
				do jdx=1,fragnatm(jfrag)
					jatm=frag(jfrag,jdx)
                    call calcAAele(iatm,jatm,eleval)
                    call calcAAvdW(iatm,jatm,repval,dispval)
					write(10,"(2i7,':  ',f8.3,4f13.2)") iatm,jatm,atomdistA(iatm,jatm,0),eleval,repval,dispval,eleval+repval+dispval
				end do
			end do
		end do
	end do
	close(10)
	write(*,"(a)") " Interatomic total interaction energies have been outputted to interatm.txt in current folder!"
end if

!Output contribution of each atom to total interfragment interaction energy
write(*,"(/,a)") " Contribution of each atom in defined fragments to overall interfragment interaction energies:"
do ifrag=1,nfrag
	do idx=1,fragnatm(ifrag)
		iatm=frag(ifrag,idx)
		write(*,"(' Atom',i5,'(',a,')   Elec:',f8.2,'  Rep:',f8.2,'  Disp:',f8.2,'  Total:',f8.2)") &
        iatm,ind2name(a(iatm)%index),eleatm(iatm),repatm(iatm),dispatm(iatm),totatm(iatm)
	end do
end do

!Output .pqr files
if (ioutatmpqr==1) then
	open(10,file="atmint_tot.pqr",status="replace")
	write(10,"('REMARK   Generated by Multiwfn, totally',i10,' atoms')") ncenter
	do i=1,ncenter
		write(10,"(a6,i5,1x,a4,1x,a3, 1x,a1,i4,4x,3f8.3,f13.4,f9.4,a2)") &
		"HETATM",i,' '//ind2name_up(a(i)%index)//' ',"MOL",'A',1,a(i)%x*b2a,a(i)%y*b2a,a(i)%z*b2a,totatm(i),vdwr(a(i)%index)*b2a,adjustr(ind2name_up(a(i)%index))
	end do
	write(10,"('END')")
	open(10,file="atmint_ele.pqr",status="replace")
	write(10,"('REMARK   Generated by Multiwfn, totally',i10,' atoms')") ncenter
	do i=1,ncenter
		write(10,"(a6,i5,1x,a4,1x,a3, 1x,a1,i4,4x,3f8.3,f13.4,f9.4,a2)") &
		"HETATM",i,' '//ind2name_up(a(i)%index)//' ',"MOL",'A',1,a(i)%x*b2a,a(i)%y*b2a,a(i)%z*b2a,eleatm(i),vdwr(a(i)%index)*b2a,adjustr(ind2name_up(a(i)%index))
	end do
	write(10,"('END')")
	open(10,file="atmint_rep.pqr",status="replace")
	write(10,"('REMARK   Generated by Multiwfn, totally',i10,' atoms')") ncenter
	do i=1,ncenter
		write(10,"(a6,i5,1x,a4,1x,a3, 1x,a1,i4,4x,3f8.3,f13.4,f9.4,a2)") &
		"HETATM",i,' '//ind2name_up(a(i)%index)//' ',"MOL",'A',1,a(i)%x*b2a,a(i)%y*b2a,a(i)%z*b2a,repatm(i),vdwr(a(i)%index)*b2a,adjustr(ind2name_up(a(i)%index))
	end do
	write(10,"('END')")
	open(10,file="atmint_disp.pqr",status="replace")
	write(10,"('REMARK   Generated by Multiwfn, totally',i10,' atoms')") ncenter
	do i=1,ncenter
		write(10,"(a6,i5,1x,a4,1x,a3, 1x,a1,i4,4x,3f8.3,f13.4,f9.4,a2)") &
		"HETATM",i,' '//ind2name_up(a(i)%index)//' ',"MOL",'A',1,a(i)%x*b2a,a(i)%y*b2a,a(i)%z*b2a,dispatm(i),vdwr(a(i)%index)*b2a,adjustr(ind2name_up(a(i)%index))
	end do
	write(10,"('END')")
	open(10,file="atmint_vdW.pqr",status="replace")
	write(10,"('REMARK   Generated by Multiwfn, totally',i10,' atoms')") ncenter
	do i=1,ncenter
		write(10,"(a6,i5,1x,a4,1x,a3, 1x,a1,i4,4x,3f8.3,f13.4,f9.4,a2)") &
		"HETATM",i,' '//ind2name_up(a(i)%index)//' ',"MOL",'A',1,a(i)%x*b2a,a(i)%y*b2a,a(i)%z*b2a,repatm(i)+dispatm(i),vdwr(a(i)%index)*b2a,adjustr(ind2name_up(a(i)%index))
	end do
	write(10,"('END')")
	write(*,*)
	write(*,"(a)") " atmint_tot.pqr, atmint_ele.pqr, atmint_rep.pqr, atmint_disp.pqr, atmint_vdW.pqr have been exported to current folder. &
	&Their atomic charge fields record atom contribution to total/electrostatic/repulsive/dispersion/vdW interaction energy between all fragments, &
	&respectively. the radius column corresponds to Bondi vdW radii"
	close(10)
end if

!Output interfragment interaction energies
write(*,*)
write(*,*) "Interaction energy components between all fragments:" 
write(*,*) "                        Electrostatic   Repulsion   Dispersion     Total"
do ifrag=1,nfrag
	do jfrag=ifrag+1,nfrag
		write(*,"(' Frag',i4,' -- Frag',i4,':',4f13.2)") ifrag,jfrag,elemat(ifrag,jfrag),repmat(ifrag,jfrag),dispmat(ifrag,jfrag),totmat(ifrag,jfrag)
	end do
end do

deallocate(elemat,repmat,dispmat,totmat)
goto 10

end subroutine


!!----- Calculate atom-atom electrostatic interaction using forcefield
subroutine calcAAele(iatm,jatm,eleval)
use defvar
use util
use EDA_FF_mod
implicit real*8 (a-h,o-z)
integer iatm,jatm
real*8 eleval
if (ielemode==1) then
	eleval=a(iatm)%charge*a(jatm)%charge/atomdist(iatm,jatm,1)
else
	eleval=a(iatm)%charge*a(jatm)%charge/atomdist(iatm,jatm,1)**2
end if
eleval=eleval*au2kJ
end subroutine

!!----- Calculate atom-atom exchange-repulsion (repval) and dispersion interaction (dispval) using forcefield
subroutine calcAAvdW(iatm,jatm,repval,dispval)
use defvar
use util
use EDA_FF_mod
implicit real*8 (a-h,o-z)
integer iatm,jatm
real*8 repval,dispval
if (ivdwmode==1) then !UFF. The unit obtained here is temporarily in kcal/mol
	Dij=dsqrt(parmA(iatm)*parmA(jatm))*cal2J !Well depth in kJ/mol
	Xij=dsqrt(parmB(iatm)*parmB(jatm)) !vdW distance
else if (ivdwmode==2) then !AMBER99 & GAFF
	Dij=dsqrt(parmA(iatm)*parmA(jatm))*cal2J !Well depth in kJ/mol
	Xij=parmB(iatm)+parmB(jatm) !vdW distance obtained by sum of vdW radius
end if
tmpval=(Xij/atomdistA(iatm,jatm,0))**6
repval=Dij*tmpval**2 !Exchange-repulsion
dispval=-2*Dij*tmpval !Dispersion
end subroutine


!!------ Define UFF parameter, because UFF parameters has more than one use in Multiwfn
subroutine defineUFFparm(UFF_A_in,UFF_B_in)
real*8 :: UFF_A_in(103),UFF_B_in(103)
real*8 :: UFF_A(103)=(/ & !UFF well depth (D) in kcal/mol
0.044D0,0.056D0,& !1,2 (H,He)
0.025D0,0.085D0,0.18D0,0.105D0,0.069D0,0.06D0,0.05D0,0.042D0,& !3~10 (Li~Ne)
0.03D0,0.111D0,0.505D0,0.402D0,0.305D0,0.274D0,0.227D0,0.185D0,& !11~18 (Na~Ar)
0.035D0,0.238D0,0.019D0,0.017D0,0.016D0,0.015D0,0.013D0,0.013D0,0.014D0,0.015D0,0.005D0,0.124D0,& !19~30 (K~Zn)
0.415D0,0.379D0,0.309D0,0.291D0,0.251D0,0.22D0,& !31~36 (Ga~Kr)
0.04D0,0.235D0,0.072D0,0.069D0,0.059D0,0.056D0,0.048D0,0.056D0,0.053D0,0.048D0,0.036D0,0.228D0,& !37~48 (Rb~Cd)
0.599D0,0.567D0,0.449D0,0.398D0,0.339D0,0.332D0,& !49~54 (In~Xe)
0.045D0,0.364D0,0.017D0,0.013D0,0.010D0,0.010D0,0.009D0,0.008D0,0.008D0,0.009D0,0.007D0,0.007D0,0.007D0,0.007D0,0.006D0,0.228D0,0.041D0,& !55~71 (Cs~Lu)
0.072D0,0.081D0,0.067D0,0.066D0,0.037D0,0.073D0,0.080D0,0.039D0,0.385D0,0.680D0,0.663D0,0.518D0,0.325D0,0.284D0,0.248D0,& !72~86 (Hf~Rn)
0.050D0,0.404D0,0.033D0,0.026D0,0.022D0,0.022D0,0.019D0,0.016D0,0.014D0,0.013D0,0.013D0,0.013D0,0.012D0,0.012D0,0.011D0,0.011D0,0.011D0 /) !87~103 (Fr~Lr)
real*8 :: UFF_B(103)=(/ & !UFF vdW distance (x) in Angstrom
2.886D0,2.362D0,& !1,2 (H,He)
2.451D0,2.745D0,4.083D0,3.851D0,3.660D0,3.500D0,3.364D0,3.243D0,& !3~10 (Li~Ne)
2.983D0,3.021D0,4.499D0,4.295D0,4.147D0,4.035D0,3.947D0,3.868D0,& !11~18 (Na~Ar)
3.812D0,3.399D0,3.295D0,3.175D0,3.144D0,3.023D0,2.961D0,2.912D0,2.872D0,2.834D0,3.495D0,2.763D0,& !19~30 (K~Zn)
4.383D0,4.280D0,4.230D0,4.205D0,4.189D0,4.141D0,& !31~36 (Ga~Kr)
4.114D0,3.641D0,3.345D0,3.124D0,3.165D0,3.052D0,2.998D0,2.963D0,2.929D0,2.899D0,3.148D0,2.848D0,& !37~48 (Rb~Cd)
4.463D0,4.392D0,4.420D0,4.470D0,4.50D0,4.404D0,& !49~54 (In~Xe)
4.517D0,3.703D0,3.522D0,3.556D0,3.606D0,3.575D0,3.547D0,3.520D0,3.493D0,3.368D0,3.451D0,3.428D0,3.409D0,3.391D0,3.374D0,3.355D0,3.640D0,& !55~71 (Cs~Lu)
3.141D0,3.170D0,3.069D0,2.954D0,3.120D0,2.840D0,2.754D0,3.293D0,2.705D0,4.347D0,4.297D0,4.370D0,4.709D0,4.750D0,4.765D0,& !72~86 (Hf~Rn)
4.90D0,3.677D0,3.478D0,3.396D0,3.424D0,3.395D0,3.424D0,3.424D0,3.381D0,3.326D0,3.339D0,3.313D0,3.299D0,3.286D0,3.274D0,3.248D0,3.236D0 /) !87~103 (Fr~Lr)
UFF_A_in=UFF_A
UFF_B_in=UFF_B
end subroutine


!!------ Assign van der Waals parameters for all atoms according to their types, used for FF based EDA
!FFtype, parmA and parmB should have dimension of ncenter.
!ivdwmode=1: UFF, =2: AMBER99 & GAFF
!Return value: istatus=0 means all parameters are successfully assigned.  =1: Some parameters are missing
subroutine setvdWparm(ivdwmode,FFtype,parmA,parmB,istatus)
use defvar
use util
implicit real*8 (a-h,o-z)
integer ivdwmode,istatus
real*8 parmA(ncenter),parmB(ncenter)
character(len=2) FFtype(ncenter)
real*8 :: UFF_A(103),UFF_B(103)

!AMBER99 atomic information is taken from parm99.dat of AMBERtools package, the lone pair (LP) type is not taken into account
!OM is not standard AMBER atomic type, however gview assigns carboxyl oxygen as OM, while in standard AMBER naming it should be O
integer,parameter :: nAMBERtype=62
character(len=2) :: AMBERname(nAMBERtype)=(/ "H ","HO","HS","HC","H1","H2","H3","HP","HA",&
"H4","H5","HW","HZ","O ","O2","OW","OH","OS","C*","CT","C ","N ","N3","S ","SH",&
"P ","IM","Li","IP","Na","K ","Rb","Cs","MG","C0","Zn","F ","Cl","Br","I ","IB",&
"NA","N2","N*","NC","NB","NT","NY",&  !7 types equivalent to "N "
"CA","CB","CC","CD","CK","CM","CN","CQ","CR","CV","CW","CY","CZ",&  !13 types equivalent to "C*"
"OM"/)  !Special atomic type assigned by gview. Use the same vdW parameter as "O"

real*8 :: AMBER_A(nAMBERtype)=(/ & !AMBER well depth in kcal/mol
0.0157D0,0.0000D0,0.0157D0,0.0157D0,0.0157D0,0.0157D0,0.0157D0,0.0157D0,0.0150D0,0.0150D0,0.0150D0,&
0.0000D0,0.0150D0,0.2100D0,0.2100D0,0.1520D0,0.2104D0,0.1700D0,0.0860D0,0.1094D0,0.0860D0,0.1700D0,&
0.1700D0,0.2500D0,0.2500D0,0.2000D0,0.1D0,0.0183D0,0.00277D0,0.00277D0,0.000328D0,0.00017D0,&
0.0000806D0,0.8947D0,0.459789D0,0.0125D0,0.061D0,0.265D0,0.320D0,0.40D0,0.1D0,&
0.1700D0,0.1700D0,0.1700D0,0.1700D0,0.1700D0,0.1700D0,0.1700D0,&
0.0860D0,0.0860D0,0.0860D0,0.0860D0,0.0860D0,0.0860D0,0.0860D0,0.0860D0,0.0860D0,0.0860D0,0.0860D0,0.0860D0,0.0860D0,&
0.2100D0 /)
real*8 :: AMBER_B(nAMBERtype)=(/ & !AMBER vdW radii in Angstrom
0.6000D0,0.0000D0,0.6000D0,1.4870D0,1.3870D0,1.2870D0,1.1870D0,1.1000D0,1.4590D0,1.4090D0,1.3590D0,0.0000D0,1.4590D0,&
1.6612D0,1.6612D0,1.7683D0,1.7210D0,1.6837D0,1.9080D0,1.9080D0,1.9080D0,1.8240D0,1.8240D0,2.0000D0,2.0000D0,2.1000D0,&
2.47D0,1.1370D0,1.8680D0,1.8680D0,2.6580D0,2.9560D0,3.3950D0,0.7926D0,1.7131D0,1.10D0,1.75D0,1.948D0,2.22D0,2.35D0,5.0D0,&
1.8240D0,1.8240D0,1.8240D0,1.8240D0,1.8240D0,1.8240D0,1.8240D0,&
1.9080D0,1.9080D0,1.9080D0,1.9080D0,1.9080D0,1.9080D0,1.9080D0,1.9080D0,1.9080D0,1.9080D0,1.9080D0,1.9080D0,1.9080D0,&
1.6612D0 /)

!GAFF atomic information is taken from gaff.dat of AMBERtools package
integer,parameter :: nGAFFtype=83
character(len=2) :: GAFFname(nGAFFtype)=(/ &
"h1","h2","h3","h4","h5","ha","hc","hn","ho","hp","hs","hw","hx","o ",&
"oh","os","op","oq","ow","c ","c1","c2","c3","ca","cc","cd","ce","cf",&
"cg","ch","cp","cq","cu","cv","cx","cy","cz","n ","ni","nj","n1","n2",&
"n3","np","nq","n4","nk","nl","na","nb","nc","nd","ne","nf","nh","nm",&
"nn","no","s ","s2","s4","s6","sx","sy","sh","ss","sp","sq","p2","p3",&
"p4","p5","pb","pc","pd","pe","pf","px","py","f ","cl","br","i " /)
character(len=2) c2tmp
real*8 :: GAFF_A(nGAFFtype)=(/ & !GAFF well depth in kcal/mol
0.0157D0,0.0157D0,0.0157D0,0.0150D0,0.0150D0,0.0150D0,0.0157D0,0.0157D0,&
0.0000D0,0.0157D0,0.0157D0,0.0000D0,0.0157D0,0.2100D0,0.2104D0,0.1700D0,&
0.1700D0,0.1700D0,0.1520D0,0.0860D0,0.2100D0,0.0860D0,0.1094D0,0.0860D0,&
0.0860D0,0.0860D0,0.0860D0,0.0860D0,0.2100D0,0.2100D0,0.0860D0,0.0860D0,&
0.0860D0,0.0860D0,0.0860D0,0.0860D0,0.0860D0,0.1700D0,0.1700D0,0.1700D0,&
0.1700D0,0.1700D0,0.1700D0,0.1700D0,0.1700D0,0.1700D0,0.1700D0,0.1700D0,&
0.1700D0,0.1700D0,0.1700D0,0.1700D0,0.1700D0,0.1700D0,0.1700D0,0.1700D0,&
0.1700D0,0.1700D0,0.2500D0,0.2500D0,0.2500D0,0.2500D0,0.2500D0,0.2500D0,&
0.2500D0,0.2500D0,0.2500D0,0.2500D0,0.2000D0,0.2000D0,0.2000D0,0.2000D0,&
0.2000D0,0.2000D0,0.2000D0,0.2000D0,0.2000D0,0.2000D0,0.2000D0,0.061D0,0.265D0,0.420D0,0.50D0 /)
real*8 :: GAFF_B(nGAFFtype)=(/ & !GAFF vdW radii in Angstrom
1.3870D0,1.2870D0,1.1870D0,1.4090D0,1.3590D0,1.4590D0,1.4870D0,0.6000D0,0.0000D0,0.6000D0,0.6000D0,&
0.0000D0,1.1000D0,1.6612D0,1.7210D0,1.6837D0,1.6837D0,1.6837D0,1.7683D0,1.9080D0,1.9080D0,1.9080D0,&
1.9080D0,1.9080D0,1.9080D0,1.9080D0,1.9080D0,1.9080D0,1.9080D0,1.9080D0,1.9080D0,1.9080D0,1.9080D0,&
1.9080D0,1.9080D0,1.9080D0,1.9080D0,1.8240D0,1.8240D0,1.8240D0,1.8240D0,1.8240D0,1.8240D0,1.8240D0,&
1.8240D0,1.8240D0,1.8240D0,1.8240D0,1.8240D0,1.8240D0,1.8240D0,1.8240D0,1.8240D0,1.8240D0,1.8240D0,&
1.8240D0,1.8240D0,1.8240D0,2.0000D0,2.0000D0,2.0000D0,2.0000D0,2.0000D0,2.0000D0,2.0000D0,2.0000D0,&
2.0000D0,2.0000D0,2.1000D0,2.1000D0,2.1000D0,2.1000D0,2.1000D0,2.1000D0,2.1000D0,2.1000D0,2.1000D0,&
2.1000D0,2.1000D0,1.75D0,1.948D0,2.02D0,2.15D0 /)

!Fill UFF parameter
call defineUFFparm(UFF_A,UFF_B)

if (ivdwmode==1) then
	do iatm=1,ncenter
		parmA(iatm)=UFF_A(a(iatm)%index)
		parmB(iatm)=UFF_B(a(iatm)%index)
	end do
else if (ivdwmode==2) then !AMBER99 & GAFF
atmcyc:	do iatm=1,ncenter
		if (FFtype(iatm)=="UF") then !Borrow UFF parameter
			parmA(iatm)=UFF_A(a(iatm)%index)
			parmB(iatm)=UFF_B(a(iatm)%index)/2
			cycle atmcyc
		end if
		!Check if is AMBER atom type
		ntottype=nAMBERtype
		do itype=1,ntottype
			if (FFtype(iatm)==AMBERname(itype)) then
				parmA(iatm)=AMBER_A(itype)
				parmB(iatm)=AMBER_B(itype)
				cycle atmcyc
			end if
		end do
		!Check if is GAFF atom type
		ntottype=nGAFFtype
		do itype=1,ntottype
			if (FFtype(iatm)==GAFFname(itype)) then
				parmA(iatm)=GAFF_A(itype)
				parmB(iatm)=GAFF_B(itype)
				cycle atmcyc
			end if
		end do
        !Final check. GaussView always uses uppercase, if the second character is convert to lowercase, may be assignment can be successful
		ntottype=nAMBERtype
		do itype=1,ntottype
            c2tmp=FFtype(iatm)
            call uc2lc(c2tmp(2:2))
			if (c2tmp==AMBERname(itype)) then
				parmA(iatm)=AMBER_A(itype)
				parmB(iatm)=AMBER_B(itype)
				cycle atmcyc
			end if
		end do
		write(*,"(' Error: Unable to find parameter for atom',i5,' with type ',a)") iatm,FFtype(iatm)
		write(*,"(a)") " If the element is indeed defined by the forcefield, please check if spelling and capitalization is correct"
		write(*,*) "Press ENTER button to cancel calculation"
		read(*,*)
		istatus=1
		return
	end do atmcyc
end if

istatus=0
end subroutine





!====================================================
!==== Shubin Liu's energy decomposition analysis ====
!====================================================
subroutine EDA_SBL
use defvar
use util
implicit real*8 (a-h,o-z)
character c200tmp*200

write(*,*) "Citation: J. Chem. Phys., 126, 244103 (2007)"
write(*,*)

write(*,*) "Input path of Gaussian output file with ""ExtraLinks=L608"", e.g. C:\Yohane.out"
do while(.true.)
	read(*,"(a)") c200tmp
	inquire(file=c200tmp,exist=alive)
	if (alive) exit
	write(*,*) "Cannot find the file, input again"
end do

open(10,file=c200tmp,status="old")
call loclabel(10,"ET=",ifound)
if (ifound==0) then
	write(*,"(a)") " Error: Unable to find ""ET="" term, please double check your Gaussian input file and Multiwfn manual"
	write(*,*) "Press ENTER button to exit"
	read(*,*)
	return
end if

read(10,"(a)") c200tmp
read(c200tmp(6:),*) ET
read(c200tmp(37:),*) EJ
read(c200tmp(71:),*) ENuc
!Frequently, the EV is quite large making the corresponding output is *****. Therefore, EV will be obtained as EV=ENTVJ-ET-EJ-ENuc

call loclabel(10,"Ex= ")
read(10,"(18x,f12.6,4x,f12.6,4x,f12.6)") ENTVJ,Ex,Ec
EV=ENTVJ-ET-EJ-ENuc
close(10)
write(*,*) "Data has been successfully loaded from this file"

write(*,*)
write(*,*) "Calculating E_steric (Weizsacker kinetic energy)"
iuserfunc_old=iuserfunc
iuserfunc=5
call intfunc_silent(100,TW)
iuserfunc=iuserfunc_old

E_elst=EJ+EV+ENuc
E_quan=ET-TW+Ex+Ec
E_tot=TW+E_elst+E_quan !Equivalent to ET+Ex+Ec+EJ+EV+ENuc
write(*,"(/,a,f16.6,' Hartree')") " Electronic kinetic energy (ET):",ET
write(*,"(a,f16.6,' Hartree')") " Weizsacker kinetic energy (TW):",TW
write(*,"(a,f16.6,' Hartree')") " Interelectronic Coulomb repulsion energy (EJ):",EJ
write(*,"(a,f16.6,' Hartree')") " Internuclear Coulomb repulsion energy (ENuc):",ENuc
write(*,"(a,f16.6,' Hartree')") " Nuclear-electronic Coulomb attraction energy (EV):",EV
write(*,"(a,f16.6,' Hartree')") " Energy without electronic correlation (ET+EV+EJ+ENuc):",ET+EV+EJ+ENuc !Corresponding to the "ENTVJ" term in output file
write(*,"(a,f16.6,' Hartree')") " Exchange correlation energy (Ex):",Ex
write(*,"(a,f16.6,' Hartree')") " Coulomb correlation energy (Ec):",Ec
write(*,"(a,f16.6,' Hartree')") " Pauli kinetic energy (ET-TW):",ET-TW
write(*,*)
write(*,*) "----- EDA-SBL energy decomposition terms:"
write(*,"(a,f16.6,' Hartree')") " E_steric:       ",TW
write(*,"(a,f16.6,' Hartree')") " E_electrostatic:",E_elst
write(*,"(a,f16.6,' Hartree')") " E_quantum:      ",E_quan
write(*,"(/,a,f16.6,' Hartree')") " E_total:        ",E_tot

!I found for G16 A.03 with M06-2X, the E_tot shown above, which is exactly equal to "ETot=" printed by L608, is remarkably
!different to the single point energy printed in either output file or fch file. By comparing with G09, I found the reason is
!that the "Ec=" shown by G16 with M06-2X is incorrect
!Same problem was found for G03 E.01+B3LYP and G16 A.03+B3LYP, while G09 D.01 works normally with B3LYP and M06-2X
diff=totenergy-E_tot
if (abs(diff)>1D-4) then
	write(*,"(/,a,f14.6,a)") " Warning: The total energy shown above is detectably different to the total energy (",totenergy," a.u.) in fch/fchk file! &
	&This issue is known in some versions of Gaussian for certain DFT functionals, the reason is that the &
	&correlation energy printed by Link 608 is inaccurate. You are suggested to either try to use other Gaussian version (G09 D.01 seems always gives correct result), or try to use other functionals"
	write(*,*) "Press ENTER button to continue"
	read(*,*)
end if
end subroutine





!!======================================================================
!!======== Analysis of atomic contribution to dispersion energy ========
!!======================================================================
subroutine atomdispcontri
use defvar
use util
implicit real*8 (a-h,o-z)
real*8 dispmat(ncenter,ncenter),atomdisp(ncenter),tmparr(ncenter)
real*8,allocatable :: dispmattmp(:,:),atomdisptmp(:)
real*8 :: aparm=0.5D0
character selectyn,c200tmp*200,c2000tmp*2000
integer,allocatable :: atmlist(:),atmlist2(:)

write(*,"(/,a)") " Note: All data given in this function comes from DFT-D3(BJ) dispersion correction energy with B3LYP parameters, three-body terms are not taken into account"
do while(.true.)
    write(*,*)
    call menutitle("Analysis of atomic contribution to dispersion energy",10,2)
    write(*,"(a,f7.4)") " -1 Set alpha parameter for calculating dispersion density, current:",aparm
    write(*,*) "0 Return"
    write(*,"(a)") " 1 Calculate atomic contributions to dispersion energy for current system"
    write(*,"(a)") " 2 Calculate dispersion density for current system"
    write(*,"(a)") " 3 Calculate difference of atomic contributions to dispersion energy between current and another systems"
    write(*,"(a)") " 4 Calculate dispersion density difference between current and another systems"
    write(*,*) "5 Calculate contribution of a fragment to dispersion energy"
    write(*,*) "6 Calculate dispersion interaction energy between two fragments"
    read(*,*) isel
    
    if (isel==0) then
        exit
    else if (isel==-1) then
        write(*,*) "Input alpha parameter, e.g. 0.5"
        read(*,*) aparm
    else if (isel==1) then
        call get_atomdisp(atomdisp,dispmat,"b3-lyp")
        write(*,*)
        write(*,*) "Atomic contribution to dispersion energy"
        do iatm=1,ncenter
            write(*,"(i6,'(',a,')',f10.3,' kcal/mol')") iatm,a(iatm)%name,atomdisp(iatm)
        end do
        write(*,*)
        write(*,*) "If outputting atomdisp.pqr, in which the ""charge"" property corresponds to &
        &atomic contribution to dispersion interaction energy in kcal/mol? (y/n)"
        read(*,*) selectyn
        if (selectyn=='y') then
            tmparr(:)=a(:)%charge
            a(:)%charge=atomdisp(:)
            call outpqr("atomdisp.pqr",10)
            a(:)%charge=tmparr(:)
            write(*,*) "Done! atomdisp.pqr has been exported in current folder"
        end if
        
    else if (isel==2) then
        call get_atomdisp(atomdisp,dispmat,"b3-lyp")
        call setgrid(1,igridsel)
        allocate(cubmat(nx,ny,nz))
        cubmat=0
        do k=1,nz
	        do j=1,ny
		        do i=1,nx
			        call getgridxyz(i,j,k,tmpx,tmpy,tmpz)
                    do iatm=1,ncenter
                        dist2=(tmpx-a(iatm)%x)**2+(tmpy-a(iatm)%y)**2+(tmpz-a(iatm)%z)**2
                        tmpval=atomdisp(iatm)*exp(-aparm*dist2)
                        cubmat(i,j,k)=cubmat(i,j,k)+tmpval
                    end do
		        end do
	        end do
        end do
        cubmat=cubmat*(pi/aparm)**(-1.5D0)
        write(*,*)
        write(*,*) "Exporting dispersion density grid data to dispdens.cub in current folder..."
        open(10,file="dispdens.cub",status="replace")
        call outcube(cubmat,nx,ny,nz,orgx,orgy,orgz,gridv1,gridv2,gridv3,10)
        close(10)
        write(*,*) "Done!"
        
    else if (isel==3.or.isel==4) then
		write(*,*)
		write(*,*) "Input indices of the atoms of interest in current system, e.g. 3,8-10,20,29"
        write(*,*) "Press ENTER button directly will select all atoms"
        read(*,"(a)") c2000tmp
        if (c2000tmp==" ") then
			ntmp=ncenter
			allocate(atmlist(ntmp))
            forall(i=1:ncenter) atmlist(i)=i
        else
			call str2arr(c2000tmp,ntmp)
			allocate(atmlist(ntmp))
			call str2arr(c2000tmp,ntmp,atmlist)
        end if
        write(*,"(a,i6)") " Number of selected atoms:",ntmp
        write(*,*)
        write(*,*) "Input the file containing geometry information of another system, e.g. D:\Akiyama\Mio.xyz"
        do while(.true.)
	        read(*,"(a)") c200tmp
	        inquire(file=c200tmp,exist=alive)
	        if (alive) exit
	        write(*,*) "Cannot find the file, input again!"
        end do
        call dealloall(0)
        write(*,*) "Loading "//trim(c200tmp)//"..."
        call readinfile(c200tmp,1)
        write(*,*)
		write(*,*) "Input indices of the atoms of interest in just loaded system, e.g. 3,8-10,20,29"
        write(*,*) "Press ENTER button directly will select all atoms"
        write(*,"(a)") " Note: The number and order of atoms to be selected must be identical to those selected previously"
        read(*,"(a)") c2000tmp
        if (c2000tmp==" ") then
			ntmp2=ncenter
			allocate(atmlist2(ntmp2))
            forall(i=1:ncenter) atmlist2(i)=i
        else
			call str2arr(c2000tmp,ntmp2)
			allocate(atmlist2(ntmp2))
			call str2arr(c2000tmp,ntmp2,atmlist2)
        end if
        write(*,"(a,i6)") " Number of selected atoms:",ntmp2
        if (ntmp2/=ntmp) then
			write(*,"(' The number of atoms selected this time is',i6,', which is different to that selected previously,',i6)") ntmp2,ntmp
            write(*,*) "Press ENTER button to return"
            deallocate(atmlist,atmlist2)
            cycle
        end if
        call get_atomdisp(tmparr,dispmat,"b3-lyp")
        call dealloall(0)
        write(*,*)
        write(*,*) "Reloading "//trim(filename)//"..."
        call readinfile(filename,1)
        call get_atomdisp(atomdisp,dispmat,"b3-lyp")
        atomdisp(atmlist(:))=atomdisp(atmlist(:))-tmparr(atmlist2(:))
        write(*,"(a)") " Difference in atomic contribution to dispersion energy between the two systems (kcal/mol)"
        do itmp=1,ntmp
            write(*,"(i6,'(',a,')',f10.3,' kcal/mol')") atmlist(itmp),a(atmlist(itmp))%name,atomdisp(atmlist(itmp))
        end do
        do itmp=1,ncenter
			if (all(atmlist(:)/=itmp)) atomdisp(itmp)=0 !Make value of uninterested atoms zero
        end do
        deallocate(atmlist,atmlist2)
        if (isel==3) then
            write(*,*)
            write(*,*) "If outputting diffatomdisp.pqr, in which the ""charge"" property corresponds to &
            &atomic contribution to dispersion interaction energy in kcal/mol? (y/n)"
            read(*,*) selectyn
            if (selectyn=='y') then
                tmparr(:)=a(:)%charge
                a(:)%charge=atomdisp(:)
                call outpqr("diffatomdisp.pqr",10)
                a(:)%charge=tmparr(:)
                write(*,*) "Done! diffatomdisp.pqr has been exported in current folder"
            end if
        else
            call setgrid(1,igridsel)
            allocate(cubmat(nx,ny,nz))
            cubmat=0
            do k=1,nz
	            do j=1,ny
		            do i=1,nx
			            call getgridxyz(i,j,k,tmpx,tmpy,tmpz)
                        do iatm=1,ncenter
                            dist2=(tmpx-a(iatm)%x)**2+(tmpy-a(iatm)%y)**2+(tmpz-a(iatm)%z)**2
                            tmpval=atomdisp(iatm)*exp(-aparm*dist2)
                            cubmat(i,j,k)=cubmat(i,j,k)+tmpval
                        end do
		            end do
	            end do
            end do
            cubmat=cubmat*(pi/aparm)**(-1.5D0)
            write(*,"(/,a)") " Exporting dispersion density difference grid data to dispdensdiff.cub in current folder..."
            open(10,file="dispdensdiff.cub",status="replace")
            call outcube(cubmat,nx,ny,nz,orgx,orgy,orgz,gridv1,gridv2,gridv3,10)
            close(10)
            write(*,*) "Done!"
        end if
        
    else if (isel==5) then
        call get_atomdisp(atomdisp,dispmat,"b3-lyp")
        do while(.true.)
			write(*,*)
			write(*,*) "Input indices of the atoms in the fragment, e.g. 3,8-10,20,29"
            write(*,*) "Input ""q"" can exit"
            read(*,"(a)") c2000tmp
            if (index(c2000tmp,'q')/=0) then
				exit
            else
				call str2arr(c2000tmp,ntmp)
				allocate(atmlist(ntmp))
				call str2arr(c2000tmp,ntmp,atmlist)
                fragdisp=sum(atomdisp(atmlist(:)))
				write(*,"(' Dispersion energy contributed by this fragment:',f12.3,' kcal/mol')") fragdisp
                deallocate(atmlist)
            end if
        end do
        
    else if (isel==6) then
		if (ifPBC/=0) then
			write(*,*) "Error: This function does not support periodic system!"
		    write(*,*) "Press ENTER button to return"
		    read(*,*)
		    cycle
		end if
        call get_atomdisp(atomdisp,dispmat,"b3-lyp")
        do while(.true.)
			write(*,*)
			write(*,*) "Input indices of the atoms in fragment 1, e.g. 3,8-10,20,29"
            write(*,*) "Input ""q"" can exit"
            read(*,"(a)") c2000tmp
            if (index(c2000tmp,'q')/=0) then
				exit
            else
				call str2arr(c2000tmp,ntmp)
				allocate(atmlist(ntmp))
				call str2arr(c2000tmp,ntmp,atmlist)
            end if
			write(*,*)
			write(*,*) "Input indices of the atoms in fragment 2, e.g. 1,2,4-7"
            read(*,"(a)") c2000tmp
			call str2arr(c2000tmp,ntmp2)
			allocate(atmlist2(ntmp2))
			call str2arr(c2000tmp,ntmp2,atmlist2)
            tmpval=0
            do idx=1,ntmp
				do jdx=1,ntmp2
					tmpval=tmpval+dispmat(atmlist(idx),atmlist2(jdx))
				end do
            end do
			write(*,"(' Dispersion interaction energy between the fragments:',f12.3,' kcal/mol')") tmpval
            deallocate(atmlist,atmlist2)
        end do

    end if
end do
end subroutine



!!--------- Generate pairwise dispersion interaction energy matrix between various atoms by invoking dftd3 code
!atomdisp(i) is dispersion energy contribution by atom i (kcal/mol)
!dispmat(i,j) is the dispersion energy (kcal/mol) between atoms i and j. Sum of all elements correspond to twice of dispersion correction energy
!For periodic systems, dispmat(i,j) considers all cells, and hence (i,i) is no longer zero due to interaction between atom i and its image atom
!If DFTname is empty, user will be asked to input the name
subroutine get_atomdisp(atomdisp,dispmat,DFTname)
use defvar
use util
implicit real*8 (a-h,o-z)
real*8 atomdisp(ncenter),dispmat(ncenter,ncenter)
integer maplist(ncenter)
character(len=*) DFTname
character c200tmp*200

inquire(file=dftd3path,exist=alive)
if (.not.alive) then
    write(*,"(a)") " Path of executable file of dftd3 code was not properly defined by ""dftd3path"" in settings.ini, &
    &now please input its actual path, e.g. D:\study\dftd3_bin\dftd3.exe"
    do while(.true.)
        read(*,"(a)") dftd3path
	    inquire(file=dftd3path,exist=alive)
	    if (alive) exit
	    write(*,*) "Cannot find the file, input again!"
    end do
end if

if (DFTname==" ") then
    write(*,*) "Input exchange-correlation functional name, available names:"
    write(*,"(a)") " b-p, b-lyp, revpbe, rpbe, b97-d, pbe, rpw86-pbe, b3-lyp, tpss, hf, tpss0, pbe0, hse06, revpbe38, pw6b95, &
    &b2-plyp, dsd-blyp, dsd-blyp-fc, bop, mpwlyp, o-lyp, pbesol, bpbe, opbe, ssb, revssb, otpss, b3pw91, bh-lyp, revpbe0, &
    &tpssh, mpw1b95, pwb6k, b1b95, bmk, cam-b3lyp, lc-wpbe, b2gp-plyp, ptpss, pwpb95"
    read(*,"(a)") DFTname
end if

!Run dftd3 code
if (ifPBC==0) then
	forall(i=1:ncenter) maplist(i)=i
	call outxyz("dftd3_tmp.xyz",10)
	c200tmp=trim(dftd3path)//' '//"dftd3_tmp.xyz"//' -func '//trim(DFTname)//' -bj -anal > dftd3_dispmat.txt'
else
	!POSCAR records atoms in the order of types, so constructing a list for mapping atom in POSCAR to atoms in current system
	itmp=0
	do iele=1,nelesupp
		do iatm=1,ncenter
			if (a(iatm)%index==iele) then
				itmp=itmp+1
                maplist(itmp)=iatm
			end if
		end do
	end do
	call outPOSCAR("dftd3_POSCAR",10)
	c200tmp=trim(dftd3path)//' '//"dftd3_POSCAR"//' -pbc -func '//trim(DFTname)//' -bj -anal > dftd3_dispmat.txt'
end if
write(*,"(a)") " Running "//trim(c200tmp)
call system(c200tmp)

!Extract interatomic dispersion interaction
open(10,file="dftd3_dispmat.txt",status="old")
call loclabel(10,"pair  atoms",ifound)
read(10,*)
dispmat(:,:)=0
atomdisp(:)=0
do while (.true.)
	read(10,*,iostat=ierror) iatm,jatm,tmpval
    if (ierror/=0) exit
    dispmat(maplist(iatm),maplist(jatm))=tmpval
    dispmat(maplist(jatm),maplist(iatm))=tmpval
    !write(*,"(2i6,f12.6)") maplist(iatm),maplist(jatm),dispmat(maplist(iatm),maplist(jatm))
    if (iatm==jatm) then
		atomdisp(maplist(iatm))=atomdisp(maplist(iatm))+tmpval
    else
		atomdisp(maplist(iatm))=atomdisp(maplist(iatm))+tmpval/2
		atomdisp(maplist(jatm))=atomdisp(maplist(jatm))+tmpval/2
    end if
end do
close(10)
if (ifPBC==0) then
	call delfile("dftd3_tmp.xyz dftd3_dispmat.txt .EDISP histo.dat")
else
	call delfile("dftd3_POSCAR dftd3_dispmat.txt .EDISP histo.dat")
end if

write(*,*) "Pairwise dispersion interaction energy matrix has been generated"
write(*,"(/,' Total dispersion energy:',f12.3,' kcal/mol')") sum(atomdisp)
end subroutine



!==============================================================================
! Mayer's Hilbert-Space Energy Decomposition Analysis (CECA / PCCP 2012)
! Refs: I. Mayer, PCCP 14, 337 (2012); CPL 332, 381 (2000); 382, 265 (2003);
!       PCCP 8, 4630 (2006). Native Fortran 2008 using Multiwfn's eri_mod.
!==============================================================================
module EDA_Mayer_mod
use defvar
use util
use eri_mod
implicit none
private

public :: mayer_eda_res_t, mayer_eda_compute, mayer_eda_free
public :: mayer_eda_print_main, mayer_eda_print_phys, mayer_eda_set_refs, mayer_eda_frag

type :: mayer_eda_res_t
    integer :: nat = 0, nbas = 0
    logical :: is_open = .false.
    real(dp) :: E_tot = 0.0_dp, E_nuc = 0.0_dp, E_1e = 0.0_dp, E_T = 0.0_dp, E_V = 0.0_dp
    real(dp) :: E_2e = 0.0_dp, E_J_tot = 0.0_dp, E_K_tot = 0.0_dp, E_34c_tot = 0.0_dp
    real(dp) :: min_S_eig_1c = 1.0_dp, min_S_eig_2c = 1.0_dp
    ! E_main: PCCP 2012 (closed-shell) or Exact E1 (open-shell)
    real(dp), allocatable :: E_main(:,:), E_ceca(:,:), E_elec(:,:), E_ptchg(:,:), E_pen(:,:)
    real(dp), allocatable :: E_exch(:,:), E_over(:,:), E_fin(:,:), E_kin2c(:,:)
    real(dp), allocatable :: pop_mull(:), q_mull(:), B_mayer(:,:)
end type mayer_eda_res_t

type :: mayer_ws_t
    type(eri_env_t) :: env
    integer :: nat = 0, nbas = 0, nsh = 0, n_thr = 1, qbuf_len = 1
    logical :: is_open = .false.
    integer, allocatable :: at_nsh(:), at_nbas(:), at_sh(:,:), at_bas(:,:), bas_at(:), bas_loc_at(:)
    real(dp), allocatable :: S_mat(:,:), T_mat(:,:), V_atom(:,:,:), PS_tot(:,:), PS_a(:,:), PS_b(:,:)
    real(dp), allocatable :: A_proj(:,:), PA_proj(:,:), Ca_proj(:,:), Cb_proj(:,:), e1c_P(:)
    real(dp), allocatable :: E_e1(:,:), E_e2(:,:), E_ceca_t2(:,:), E_34c(:,:), E_ion(:,:)
end type mayer_ws_t

contains

subroutine mayer_eda_free(res)
    type(mayer_eda_res_t), intent(inout) :: res
    if (allocated(res%E_main)) deallocate(res%E_main, res%E_ceca, res%E_elec, res%E_ptchg, res%E_pen, &
        res%E_exch, res%E_over, res%E_fin, res%E_kin2c, res%pop_mull, res%q_mull, res%B_mayer)
    res%nat = 0; res%nbas = 0; res%is_open = .false.
end subroutine mayer_eda_free

subroutine mayer_sym_inv_safe(n, S_in, S_inv, min_eig)
    integer, intent(in) :: n
    real(dp), intent(in) :: S_in(n, n)
    real(dp), intent(out) :: S_inv(n, n), min_eig
    real(dp), allocatable :: tmp(:,:), U(:,:), ev(:)
    integer :: k, istat
    S_inv = 0.0_dp; min_eig = 1.0_dp
    if (n <= 0) return
    if (n == 1) then
        min_eig = S_in(1, 1); if (S_in(1, 1) > 1.0e-12_dp) S_inv(1, 1) = 1.0_dp / S_in(1, 1); return
    end if
    allocate(tmp(n, n), U(n, n), ev(n)); tmp = S_in
    call diagsymat(tmp, U, ev, istat)
    if (istat == 0) then
        min_eig = minval(ev)
        do k = 1, n
            if (ev(k) > 1.0e-12_dp) S_inv = S_inv + (1.0_dp / ev(k)) * spread(U(:, k), 2, n) * spread(U(:, k), 1, n)
        end do
    end if
    deallocate(tmp, U, ev)
end subroutine mayer_sym_inv_safe

subroutine mayer_make_sp(sh_list, nsh_s, sp1, sp2)
    integer, intent(in) :: nsh_s, sh_list(nsh_s)
    integer, intent(out) :: sp1(nsh_s*(nsh_s+1)/2), sp2(nsh_s*(nsh_s+1)/2)
    integer :: i, j, k
    k = 0
    do i = 1, nsh_s
        do j = 1, i; k = k + 1; sp1(k) = sh_list(i); sp2(k) = sh_list(j); end do
    end do
end subroutine mayer_make_sp

function mayer_contract_1c_ns(ws, nsh_A, sh_A, M_tot, M_a, M_b, work, q_buf) result(val_out)
    type(mayer_ws_t), intent(in) :: ws
    integer, intent(in) :: nsh_A, sh_A(nsh_A)
    real(dp), intent(in) :: M_tot(:,:), M_a(:,:), M_b(:,:)
    type(eri_work_t), intent(inout) :: work
    real(dp), intent(inout) :: q_buf(:)
    real(dp) :: val_out, w_q, v, cJ, cK
    integer :: np_A, p1, p2, ish, jsh, ksh, lsh, i0, j0, k0, l0, nba, nbb, nbc, nbd, ka, kb, kc, kd, idx, mu, nu, la, si
    integer, allocatable :: sp1(:), sp2(:)

    val_out = 0.0_dp; if (nsh_A <= 0) return
    np_A = nsh_A * (nsh_A + 1) / 2; allocate(sp1(np_A), sp2(np_A))
    call mayer_make_sp(sh_A, nsh_A, sp1, sp2)
    do p1 = 1, np_A
        ish = sp1(p1); jsh = sp2(p1); if (ws%env%Q_mat(ish, jsh) <= 1.0e-16_dp) cycle
        i0 = ws%env%shells(ish)%bas_start; nba = ws%env%shells(ish)%nbas
        j0 = ws%env%shells(jsh)%bas_start; nbb = ws%env%shells(jsh)%nbas
        do p2 = 1, p1
            ksh = sp1(p2); lsh = sp2(p2); if (ws%env%Q_mat(ish, jsh)*ws%env%Q_mat(ksh, lsh) <= 1.0e-18_dp) cycle
            k0 = ws%env%shells(ksh)%bas_start; nbc = ws%env%shells(ksh)%nbas
            l0 = ws%env%shells(lsh)%bas_start; nbd = ws%env%shells(lsh)%nbas
            call eri_shell_quartet(ws%env, ish, jsh, ksh, lsh, q_buf, work)
            w_q = 1.0_dp
            if (ish == jsh) w_q = w_q * 0.5_dp
            if (ksh == lsh) w_q = w_q * 0.5_dp
            if (p1 == p2)   w_q = w_q * 0.5_dp
            idx = 0
            do kd = 1, nbd; si = ws%bas_loc_at(l0 + kd - 1)
                do kc = 1, nbc; la = ws%bas_loc_at(k0 + kc - 1)
                    do kb = 1, nbb; nu = ws%bas_loc_at(j0 + kb - 1)
                        do ka = 1, nba
                            idx = idx + 1; v = w_q * q_buf(idx); if (abs(v) < 1.0e-15_dp) cycle
                            mu = ws%bas_loc_at(i0 + ka - 1)
                            cJ = (M_tot(nu,mu) + M_tot(mu,nu)) * (M_tot(si,la) + M_tot(la,si))
                            if (.not. ws%is_open) then
                                cK = 0.5_dp * (M_tot(nu,la)*M_tot(si,mu) + M_tot(mu,la)*M_tot(si,nu) + &
                                               M_tot(nu,si)*M_tot(la,mu) + M_tot(mu,si)*M_tot(la,nu))
                            else
                                cK = M_a(nu,la)*M_a(si,mu) + M_b(nu,la)*M_b(si,mu) + M_a(mu,la)*M_a(si,nu) + M_b(mu,la)*M_b(si,nu) + &
                                     M_a(nu,si)*M_a(la,mu) + M_b(nu,si)*M_b(la,mu) + M_a(mu,si)*M_a(la,nu) + M_b(mu,si)*M_b(la,nu)
                            end if
                            val_out = val_out + v * (cJ - cK)
                        end do
                    end do
                end do
            end do
        end do
    end do
    deallocate(sp1, sp2)
end function mayer_contract_1c_ns

function mayer_sub_1c_proj(ws, iX, iY, work, q_buf) result(x_sub)
    type(mayer_ws_t), intent(in) :: ws
    integer, intent(in) :: iX, iY
    type(eri_work_t), intent(inout) :: work
    real(dp), intent(inout) :: q_buf(:)
    real(dp) :: x_sub, dummy1(1, 1)
    integer :: nX, nY
    real(dp), allocatable :: XP(:,:), XPa(:,:), XPb(:,:)
    dummy1 = 0.0_dp; nX = ws%at_nbas(iX); nY = ws%at_nbas(iY)
    allocate(XP(nX, nX))
    XP = Ptot(ws%at_bas(1:nX,iX), ws%at_bas(1:nX,iX)) + &
         matmul(Ptot(ws%at_bas(1:nX,iX), ws%at_bas(1:nY,iY)), ws%A_proj(ws%at_bas(1:nY,iY), ws%at_bas(1:nX,iX)))
    if (.not. ws%is_open) then
        x_sub = 2.0_dp * (mayer_contract_1c_ns(ws, ws%at_nsh(iX), ws%at_sh(1:ws%at_nsh(iX), iX), XP, dummy1, dummy1, work, q_buf) - ws%e1c_P(iX))
    else
        allocate(XPa(nX, nX), XPb(nX, nX))
        XPa = Palpha(ws%at_bas(1:nX,iX), ws%at_bas(1:nX,iX)) + matmul(Palpha(ws%at_bas(1:nX,iX), ws%at_bas(1:nY,iY)), ws%A_proj(ws%at_bas(1:nY,iY), ws%at_bas(1:nX,iX)))
        XPb = Pbeta(ws%at_bas(1:nX,iX),  ws%at_bas(1:nX,iX)) + matmul(Pbeta(ws%at_bas(1:nX,iX),  ws%at_bas(1:nY,iY)), ws%A_proj(ws%at_bas(1:nY,iY), ws%at_bas(1:nX,iX)))
        x_sub = 2.0_dp * (mayer_contract_1c_ns(ws, ws%at_nsh(iX), ws%at_sh(1:ws%at_nsh(iX), iX), XP, XPa, XPb, work, q_buf) - ws%e1c_P(iX))
        deallocate(XPa, XPb)
    end if
    deallocate(XP)
end function mayer_sub_1c_proj

! Step 1: Mulliken/Mayer BO, nuclear/1e matrices, and OpenMP exact 4c 2e (E_e1, E_e2)
subroutine mayer_step1_exact(ws, res)
    type(mayer_ws_t), intent(inout) :: ws
    type(mayer_eda_res_t), intent(inout) :: res
    type(eri_work_t) :: work
    integer :: iA, iB, iC, iD, ish, jsh, ksh, lsh, ipair, jpair, k, nA, nB
    integer :: i0, j0, k0, l0, nba, nbb, nbc, nbd, ka, kb, kc, kd, idx, mu, nu, la, si
    real(dp) :: val, rij, dmax_all, qab, qcd, d_bound, w_q, tJ, tK_AC, tK_BC, tK_AD, tK_BD
    real(dp), allocatable :: E_nuc_m(:,:), E_T_m(:,:), E_V_m(:,:), D_sh(:,:), M_J(:,:), M_K(:,:), MJ_l(:,:), MK_l(:,:), q_buf(:)

    allocate(E_nuc_m(ws%nat, ws%nat), E_T_m(ws%nat, ws%nat), E_V_m(ws%nat, ws%nat))
    E_nuc_m = 0.0_dp; E_T_m = 0.0_dp; E_V_m = 0.0_dp; res%E_nuc = 0.0_dp; res%E_T = 0.0_dp; res%E_V = 0.0_dp
    do iA = 1, ws%nat
        nA = ws%at_nbas(iA)
        res%pop_mull(iA) = sum([(ws%PS_tot(ws%at_bas(k, iA), ws%at_bas(k, iA)), k = 1, nA)])
        res%q_mull(iA) = a(iA)%charge - res%pop_mull(iA)
        if (nA > 0) then
            E_T_m(iA, iA) = sum(Ptot(ws%at_bas(1:nA,iA), ws%at_bas(1:nA,iA)) * ws%T_mat(ws%at_bas(1:nA,iA), ws%at_bas(1:nA,iA)))
            E_V_m(iA, iA) = sum(Ptot(ws%at_bas(1:nA,iA), 1:ws%nbas) * ws%V_atom(ws%at_bas(1:nA,iA), 1:ws%nbas, iA))
            res%E_T = res%E_T + E_T_m(iA, iA); res%E_V = res%E_V + E_V_m(iA, iA)
        end if
        do iB = iA + 1, ws%nat
            nB = ws%at_nbas(iB)
            rij = sqrt((a(iA)%x-a(iB)%x)**2 + (a(iA)%y-a(iB)%y)**2 + (a(iA)%z-a(iB)%z)**2)
            if (rij > 1.0e-12_dp) then
                val = a(iA)%charge * a(iB)%charge / rij
                E_nuc_m(iA, iB) = val; E_nuc_m(iB, iA) = val; res%E_nuc = res%E_nuc + val
            end if
            if (nA > 0 .and. nB > 0) then
                if (.not. ws%is_open) then
                    val = sum(ws%PS_tot(ws%at_bas(1:nA,iA), ws%at_bas(1:nB,iB)) * transpose(ws%PS_tot(ws%at_bas(1:nB,iB), ws%at_bas(1:nA,iA))))
                else
                    val = 2.0_dp * (sum(ws%PS_a(ws%at_bas(1:nA,iA), ws%at_bas(1:nB,iB)) * transpose(ws%PS_a(ws%at_bas(1:nB,iB), ws%at_bas(1:nA,iA)))) + &
                                    sum(ws%PS_b(ws%at_bas(1:nA,iA), ws%at_bas(1:nB,iB)) * transpose(ws%PS_b(ws%at_bas(1:nB,iB), ws%at_bas(1:nA,iA)))))
                end if
                res%B_mayer(iA, iB) = val; res%B_mayer(iB, iA) = val
                val = 2.0_dp * sum(Ptot(ws%at_bas(1:nA,iA), ws%at_bas(1:nB,iB)) * ws%T_mat(ws%at_bas(1:nA,iA), ws%at_bas(1:nB,iB)))
                E_T_m(iA, iB) = val; E_T_m(iB, iA) = val; res%E_T = res%E_T + val
            end if
            val = 0.0_dp
            if (nA > 0) val = val + sum(Ptot(ws%at_bas(1:nA,iA), 1:ws%nbas) * ws%V_atom(ws%at_bas(1:nA,iA), 1:ws%nbas, iB))
            if (nB > 0) val = val + sum(Ptot(ws%at_bas(1:nB,iB), 1:ws%nbas) * ws%V_atom(ws%at_bas(1:nB,iB), 1:ws%nbas, iA))
            E_V_m(iA, iB) = val; E_V_m(iB, iA) = val; res%E_V = res%E_V + val
        end do
    end do
    res%E_1e = res%E_T + res%E_V; res%E_kin2c = E_T_m
    do iA = 1, ws%nat; res%E_kin2c(iA, iA) = 0.0_dp; end do

    allocate(D_sh(ws%nsh, ws%nsh), M_J(ws%nat, ws%nat), M_K(ws%nat, ws%nat)); M_J = 0.0_dp; M_K = 0.0_dp
    do ish = 1, ws%nsh
        i0 = ws%env%shells(ish)%bas_start; nba = ws%env%shells(ish)%nbas
        do jsh = 1, ish
            j0 = ws%env%shells(jsh)%bas_start; nbb = ws%env%shells(jsh)%nbas
            val = maxval(abs(Ptot(i0:i0+nba-1, j0:j0+nbb-1)))
            if (ws%is_open) val = max(val, maxval(abs(Palpha(i0:i0+nba-1, j0:j0+nbb-1))), maxval(abs(Pbeta(i0:i0+nba-1, j0:j0+nbb-1))))
            D_sh(ish, jsh) = val; D_sh(jsh, ish) = val
        end do
    end do
    dmax_all = maxval(D_sh)

    !$OMP PARALLEL PRIVATE(ipair, jpair, ish, jsh, ksh, lsh, iA, iB, iC, iD, i0, j0, k0, l0, nba, nbb, nbc, nbd, &
    !$OMP ka, kb, kc, kd, idx, mu, nu, la, si, qab, qcd, d_bound, w_q, val, tJ, tK_AC, tK_BC, tK_AD, tK_BD, &
    !$OMP work, q_buf, MJ_l, MK_l) SHARED(ws, Ptot, Palpha, Pbeta, D_sh, dmax_all, M_J, M_K) NUM_THREADS(ws%n_thr)
    call eri_work_init(work, ws%env%max_L)
    allocate(q_buf(ws%qbuf_len), MJ_l(ws%nat, ws%nat), MK_l(ws%nat, ws%nat)); MJ_l = 0.0_dp; MK_l = 0.0_dp
    !$OMP DO SCHEDULE(dynamic, 4)
    do ipair = 1, ws%env%npair
        qab = ws%env%pairs(ipair)%Q_val; if (qab * ws%env%pairs(1)%Q_val * dmax_all**2 < 1.0e-15_dp) cycle
        ish = ws%env%pairs(ipair)%ish; jsh = ws%env%pairs(ipair)%jsh
        iA = ws%env%shells(ish)%center; iB = ws%env%shells(jsh)%center
        i0 = ws%env%shells(ish)%bas_start; nba = ws%env%shells(ish)%nbas
        j0 = ws%env%shells(jsh)%bas_start; nbb = ws%env%shells(jsh)%nbas
        do jpair = 1, ipair
            qcd = ws%env%pairs(jpair)%Q_val; if (qab * qcd * dmax_all**2 < 1.0e-15_dp) exit
            ksh = ws%env%pairs(jpair)%ish; lsh = ws%env%pairs(jpair)%jsh
            d_bound = max(D_sh(ish,jsh)*D_sh(ksh,lsh), D_sh(ish,lsh)*D_sh(ksh,jsh), D_sh(jsh,lsh)*D_sh(ksh,ish), &
                          D_sh(ish,ksh)*D_sh(lsh,jsh), D_sh(jsh,ksh)*D_sh(lsh,ish))
            if (qab * qcd * d_bound < 1.0e-14_dp) cycle
            iC = ws%env%shells(ksh)%center; iD = ws%env%shells(lsh)%center
            k0 = ws%env%shells(ksh)%bas_start; nbc = ws%env%shells(ksh)%nbas
            l0 = ws%env%shells(lsh)%bas_start; nbd = ws%env%shells(lsh)%nbas
            call eri_shell_quartet(ws%env, ish, jsh, ksh, lsh, q_buf, work)
            w_q = 1.0_dp
            if (ish == jsh)     w_q = w_q * 0.5_dp
            if (ksh == lsh)     w_q = w_q * 0.5_dp
            if (ipair == jpair) w_q = w_q * 0.5_dp
            tJ = 0.0_dp; tK_AC = 0.0_dp; tK_BC = 0.0_dp; tK_AD = 0.0_dp; tK_BD = 0.0_dp; idx = 0
            do kd = 1, nbd; si = l0 + kd - 1
                do kc = 1, nbc; la = k0 + kc - 1
                    do kb = 1, nbb; nu = j0 + kb - 1
                        do ka = 1, nba
                            idx = idx + 1; val = w_q * q_buf(idx); if (abs(val) < 1.0e-15_dp) cycle
                            mu = i0 + ka - 1; tJ = tJ + val * Ptot(mu, nu) * Ptot(la, si)
                            if (.not. ws%is_open) then
                                tK_AC = tK_AC - 0.5_dp * val * Ptot(mu, si) * Ptot(la, nu)
                                tK_BC = tK_BC - 0.5_dp * val * Ptot(nu, si) * Ptot(la, mu)
                                tK_AD = tK_AD - 0.5_dp * val * Ptot(mu, la) * Ptot(si, nu)
                                tK_BD = tK_BD - 0.5_dp * val * Ptot(nu, la) * Ptot(si, mu)
                            else
                                tK_AC = tK_AC - val * (Palpha(mu,si)*Palpha(la,nu) + Pbeta(mu,si)*Pbeta(la,nu))
                                tK_BC = tK_BC - val * (Palpha(nu,si)*Palpha(la,mu) + Pbeta(nu,si)*Pbeta(la,mu))
                                tK_AD = tK_AD - val * (Palpha(mu,la)*Palpha(si,nu) + Pbeta(mu,la)*Pbeta(si,nu))
                                tK_BD = tK_BD - val * (Palpha(nu,la)*Palpha(si,mu) + Pbeta(nu,la)*Pbeta(si,mu))
                            end if
                        end do
                    end do
                end do
            end do
            MJ_l(iA,iC) = MJ_l(iA,iC) + tJ;    MJ_l(iB,iC) = MJ_l(iB,iC) + tJ
            MJ_l(iA,iD) = MJ_l(iA,iD) + tJ;    MJ_l(iB,iD) = MJ_l(iB,iD) + tJ
            MK_l(iA,iC) = MK_l(iA,iC) + tK_AC; MK_l(iB,iC) = MK_l(iB,iC) + tK_BC
            MK_l(iA,iD) = MK_l(iA,iD) + tK_AD; MK_l(iB,iD) = MK_l(iB,iD) + tK_BD
        end do
    end do
    !$OMP END DO
    !$OMP CRITICAL(mayer_jk_merge)
    M_J = M_J + MJ_l; M_K = M_K + MK_l
    !$OMP END CRITICAL(mayer_jk_merge)
    deallocate(q_buf, MJ_l, MK_l); call eri_work_free(work)
    !$OMP END PARALLEL

    res%E_J_tot = sum(M_J); res%E_K_tot = sum(M_K)
    res%E_2e = res%E_J_tot + res%E_K_tot; res%E_tot = res%E_nuc + res%E_1e + res%E_2e
    ws%E_e2 = E_nuc_m + E_T_m + E_V_m + M_J + transpose(M_J) + M_K + transpose(M_K)
    do iA = 1, ws%nat
        ws%E_e2(iA, iA) = E_T_m(iA, iA) + E_V_m(iA, iA) + M_J(iA, iA) + M_K(iA, iA)
    end do
    ws%E_e1 = ws%E_e2 - E_T_m
    do iA = 1, ws%nat
        ws%E_e1(iA, iA) = ws%E_e2(iA, iA) + 0.5_dp * (sum(E_T_m(iA, :)) - E_T_m(iA, iA))
    end do
    deallocate(D_sh, M_J, M_K, E_nuc_m, E_T_m, E_V_m)
end subroutine mayer_step1_exact

! Step 2: Atomic projectors & OpenMP 1-center CECA
subroutine mayer_step2_1c(ws, res)
    type(mayer_ws_t), intent(inout) :: ws
    type(mayer_eda_res_t), intent(inout) :: res
    type(eri_work_t) :: work
    integer :: iA, nA
    real(dp) :: eig_loc, e1_ceca, e1_ct, e2_ceca, dummy1(1, 1)
    real(dp), allocatable :: S_inv(:,:), B_at(:,:), P_AA(:,:), Ca_at(:,:), Cb_at(:,:), Pa_AA(:,:), Pb_AA(:,:), q_buf(:)

    dummy1 = 0.0_dp; ws%A_proj = 0.0_dp; ws%PA_proj = 0.0_dp; ws%e1c_P = 0.0_dp; ws%E_ceca_t2 = 0.0_dp
    if (ws%is_open) then; ws%Ca_proj = 0.0_dp; ws%Cb_proj = 0.0_dp; end if
    res%min_S_eig_1c = 1.0_dp
    do iA = 1, ws%nat
        nA = ws%at_nbas(iA); if (nA <= 0) cycle
        allocate(S_inv(nA, nA))
        call mayer_sym_inv_safe(nA, ws%S_mat(ws%at_bas(1:nA,iA), ws%at_bas(1:nA,iA)), S_inv, eig_loc)
        res%min_S_eig_1c = min(res%min_S_eig_1c, eig_loc)
        ws%A_proj(:, ws%at_bas(1:nA,iA))  = matmul(ws%S_mat(:, ws%at_bas(1:nA,iA)), S_inv)
        ws%PA_proj(:, ws%at_bas(1:nA,iA)) = matmul(ws%PS_tot(:, ws%at_bas(1:nA,iA)), S_inv)
        if (ws%is_open) then
            ws%Ca_proj(:, ws%at_bas(1:nA,iA)) = matmul(ws%PS_a(:, ws%at_bas(1:nA,iA)), S_inv)
            ws%Cb_proj(:, ws%at_bas(1:nA,iA)) = matmul(ws%PS_b(:, ws%at_bas(1:nA,iA)), S_inv)
        end if
        deallocate(S_inv)
    end do

    !$OMP PARALLEL PRIVATE(iA, nA, e1_ceca, e1_ct, e2_ceca, B_at, P_AA, Ca_at, Cb_at, Pa_AA, Pb_AA, work, q_buf) &
    !$OMP SHARED(ws, res, Ptot, Palpha, Pbeta, dummy1) NUM_THREADS(ws%n_thr)
    call eri_work_init(work, ws%env%max_L); allocate(q_buf(ws%qbuf_len))
    !$OMP DO SCHEDULE(dynamic, 1)
    do iA = 1, ws%nat
        nA = ws%at_nbas(iA); if (nA <= 0) cycle
        allocate(B_at(nA, nA), P_AA(nA, nA))
        B_at = ws%PA_proj(ws%at_bas(1:nA,iA), ws%at_bas(1:nA,iA)); P_AA = Ptot(ws%at_bas(1:nA,iA), ws%at_bas(1:nA,iA))
        e1_ceca = sum(transpose(B_at) * (ws%T_mat(ws%at_bas(1:nA,iA), ws%at_bas(1:nA,iA)) + ws%V_atom(ws%at_bas(1:nA,iA), ws%at_bas(1:nA,iA), iA)))
        e1_ct   = sum(P_AA * ws%T_mat(ws%at_bas(1:nA,iA), ws%at_bas(1:nA,iA))) + sum(Ptot(1:ws%nbas, ws%at_bas(1:nA,iA)) * ws%V_atom(1:ws%nbas, ws%at_bas(1:nA,iA), iA))
        if (.not. ws%is_open) then
            e2_ceca      = mayer_contract_1c_ns(ws, ws%at_nsh(iA), ws%at_sh(1:ws%at_nsh(iA), iA), B_at, dummy1, dummy1, work, q_buf)
            ws%e1c_P(iA) = mayer_contract_1c_ns(ws, ws%at_nsh(iA), ws%at_sh(1:ws%at_nsh(iA), iA), P_AA, dummy1, dummy1, work, q_buf)
        else
            allocate(Ca_at(nA, nA), Cb_at(nA, nA), Pa_AA(nA, nA), Pb_AA(nA, nA))
            Ca_at = ws%Ca_proj(ws%at_bas(1:nA,iA), ws%at_bas(1:nA,iA)); Cb_at = ws%Cb_proj(ws%at_bas(1:nA,iA), ws%at_bas(1:nA,iA))
            Pa_AA = Palpha(ws%at_bas(1:nA,iA), ws%at_bas(1:nA,iA));     Pb_AA = Pbeta(ws%at_bas(1:nA,iA), ws%at_bas(1:nA,iA))
            e2_ceca      = mayer_contract_1c_ns(ws, ws%at_nsh(iA), ws%at_sh(1:ws%at_nsh(iA), iA), B_at, Ca_at, Cb_at, work, q_buf)
            ws%e1c_P(iA) = mayer_contract_1c_ns(ws, ws%at_nsh(iA), ws%at_sh(1:ws%at_nsh(iA), iA), P_AA, Pa_AA, Pb_AA, work, q_buf)
            deallocate(Ca_at, Cb_at, Pa_AA, Pb_AA)
        end if
        res%E_ceca(iA, iA) = e1_ceca + e2_ceca; ws%E_ceca_t2(iA, iA) = e1_ct + e2_ceca
        deallocate(B_at, P_AA)
    end do
    !$OMP END DO
    deallocate(q_buf); call eri_work_free(work)
    !$OMP END PARALLEL
end subroutine mayer_step2_1c

! Step 3: OpenMP 2-center CECA physical breakdown & remaining 3/4-center terms
subroutine mayer_step3_2c(ws, res)
    type(mayer_ws_t), intent(inout) :: ws
    type(mayer_eda_res_t), intent(inout) :: res
    type(eri_work_t) :: work
    integer :: np_at, ip_at, iA, iB, i, k, nA, nB, nAB, nsh_sub, np_sub, p1, p2, ip_perm
    integer :: ish, jsh, ksh, lsh, i0, j0, k0, l0, nba, nbb, nbc, nbd, ka, kb, kc, kd, idx
    integer :: mu, nu, la, si, pm, pn, pl, ps_i, ml, nl, ll, sl, perms(4, 8)
    integer, allocatable :: pair_A(:), pair_B(:), bas_to_loc(:), idx_AB(:), sh_sub(:), sp1(:), sp2(:)
    real(dp) :: min_eig_2c, eig_ab, rij, e_nuc_ab, efin1, efin2A, efin2B, x_ne, xa, xb, w_q, val, tA, tB, term
    real(dp) :: x_tot2, x_ov2, x_ex2, x_bc2
    real(dp), allocatable :: efin2_diag(:), efin2_loc(:), q_buf(:), S_inv(:,:), B_AB(:,:), Ca_AB(:,:), Cb_AB(:,:)

    np_at = ws%nat * (ws%nat - 1) / 2
    allocate(pair_A(np_at), pair_B(np_at), efin2_diag(ws%nat)); efin2_diag = 0.0_dp; k = 0
    do iA = 1, ws%nat - 1
        do iB = iA + 1, ws%nat; k = k + 1; pair_A(k) = iA; pair_B(k) = iB; end do
    end do

    min_eig_2c = 1.0_dp
    !$OMP PARALLEL PRIVATE(ip_at, iA, iB, i, nA, nB, nAB, nsh_sub, np_sub, p1, p2, ip_perm, &
    !$OMP ish, jsh, ksh, lsh, i0, j0, k0, l0, nba, nbb, nbc, nbd, ka, kb, kc, kd, idx, mu, nu, la, si, &
    !$OMP pm, pn, pl, ps_i, ml, nl, ll, sl, perms, eig_ab, rij, e_nuc_ab, efin1, efin2A, efin2B, &
    !$OMP x_ne, xa, xb, w_q, val, tA, tB, term, x_tot2, x_ov2, x_ex2, x_bc2, &
    !$OMP work, q_buf, bas_to_loc, efin2_loc, idx_AB, sh_sub, sp1, sp2, S_inv, B_AB, Ca_AB, Cb_AB) &
    !$OMP REDUCTION(min: min_eig_2c) SHARED(ws, res, np_at, pair_A, pair_B, efin2_diag, Ptot, Palpha, Pbeta, a) NUM_THREADS(ws%n_thr)
    call eri_work_init(work, ws%env%max_L)
    allocate(q_buf(ws%qbuf_len), bas_to_loc(ws%nbas), efin2_loc(ws%nat)); efin2_loc = 0.0_dp
    !$OMP DO SCHEDULE(dynamic, 1)
    do ip_at = 1, np_at
        iA = pair_A(ip_at); iB = pair_B(ip_at); nA = ws%at_nbas(iA); nB = ws%at_nbas(iB); nAB = nA + nB
        efin1 = 0.0_dp; efin2A = 0.0_dp; efin2B = 0.0_dp; eig_ab = 1.0_dp
        x_ne = 0.0_dp; xa = 0.0_dp; xb = 0.0_dp; x_tot2 = 0.0_dp; x_ov2 = 0.0_dp; x_ex2 = 0.0_dp; x_bc2 = 0.0_dp
        rij = sqrt((a(iA)%x-a(iB)%x)**2 + (a(iA)%y-a(iB)%y)**2 + (a(iA)%z-a(iB)%z)**2)
        e_nuc_ab = 0.0_dp; res%E_ptchg(iA, iB) = 0.0_dp
        if (rij > 1.0e-12_dp) then
            e_nuc_ab = a(iA)%charge * a(iB)%charge / rij; res%E_ptchg(iA, iB) = res%q_mull(iA) * res%q_mull(iB) / rij
        end if

        if (nAB > 0) then
            allocate(idx_AB(nAB), S_inv(nAB, nAB), B_AB(nAB, nAB))
            if (nA > 0) idx_AB(1:nA) = ws%at_bas(1:nA, iA)
            if (nB > 0) idx_AB(nA+1:nAB) = ws%at_bas(1:nB, iB)
            bas_to_loc = 0; do i = 1, nAB; bas_to_loc(idx_AB(i)) = i; end do
            call mayer_sym_inv_safe(nAB, ws%S_mat(idx_AB, idx_AB), S_inv, eig_ab)
            min_eig_2c = min(min_eig_2c, eig_ab)
            B_AB = matmul(ws%PS_tot(idx_AB, idx_AB), S_inv)
            if (ws%is_open) then
                allocate(Ca_AB(nAB, nAB), Cb_AB(nAB, nAB))
                Ca_AB = matmul(ws%PS_a(idx_AB, idx_AB), S_inv); Cb_AB = matmul(ws%PS_b(idx_AB, idx_AB), S_inv)
            end if
            deallocate(S_inv)
            if (nA > 0) then
                x_ne = x_ne + sum(B_AB(1:nA, :) * ws%V_atom(ws%at_bas(1:nA,iA), idx_AB, iB))
                xa   = sum(ws%PA_proj(ws%at_bas(1:nA,iA), ws%at_bas(1:nA,iA)) * ws%V_atom(ws%at_bas(1:nA,iA), ws%at_bas(1:nA,iA), iB))
            end if
            if (nB > 0) then
                x_ne = x_ne + sum(B_AB(nA+1:nAB, :) * ws%V_atom(ws%at_bas(1:nB,iB), idx_AB, iA))
                xb   = sum(ws%PA_proj(ws%at_bas(1:nB,iB), ws%at_bas(1:nB,iB)) * ws%V_atom(ws%at_bas(1:nB,iB), ws%at_bas(1:nB,iB), iA))
            end if

            if (nA > 0 .and. nB > 0) then
                efin1 = sum(Ptot(idx_AB(nA+1:nAB), idx_AB(1:nA)) * ((ws%T_mat(idx_AB(nA+1:nAB), idx_AB(1:nA)) + ws%V_atom(idx_AB(nA+1:nAB), idx_AB(1:nA), iA)) - &
                            matmul(ws%A_proj(idx_AB(nA+1:nAB), idx_AB(1:nA)), ws%T_mat(idx_AB(1:nA), idx_AB(1:nA)) + ws%V_atom(idx_AB(1:nA), idx_AB(1:nA), iA)))) + &
                        sum(Ptot(idx_AB(1:nA), idx_AB(nA+1:nAB)) * ((ws%T_mat(idx_AB(1:nA), idx_AB(nA+1:nAB)) + ws%V_atom(idx_AB(1:nA), idx_AB(nA+1:nAB), iB)) - &
                            matmul(ws%A_proj(idx_AB(1:nA), idx_AB(nA+1:nAB)), ws%T_mat(idx_AB(nA+1:nAB), idx_AB(nA+1:nAB)) + ws%V_atom(idx_AB(nA+1:nAB), idx_AB(nA+1:nAB), iB))))

                nsh_sub = ws%at_nsh(iA) + ws%at_nsh(iB); np_sub = nsh_sub * (nsh_sub + 1) / 2
                allocate(sh_sub(nsh_sub), sp1(np_sub), sp2(np_sub))
                sh_sub(1:ws%at_nsh(iA)) = ws%at_sh(1:ws%at_nsh(iA), iA)
                sh_sub(ws%at_nsh(iA)+1:nsh_sub) = ws%at_sh(1:ws%at_nsh(iB), iB)
                call mayer_make_sp(sh_sub, nsh_sub, sp1, sp2)
                do p1 = 1, np_sub
                    ish = sp1(p1); jsh = sp2(p1); if (ws%env%Q_mat(ish, jsh) <= 1.0e-16_dp) cycle
                    i0 = ws%env%shells(ish)%bas_start; nba = ws%env%shells(ish)%nbas
                    j0 = ws%env%shells(jsh)%bas_start; nbb = ws%env%shells(jsh)%nbas
                    do p2 = 1, p1
                        ksh = sp1(p2); lsh = sp2(p2); if (ws%env%Q_mat(ish, jsh)*ws%env%Q_mat(ksh, lsh) <= 1.0e-16_dp) cycle
                        if (ws%env%shells(ish)%center == ws%env%shells(jsh)%center .and. ws%env%shells(ish)%center == ws%env%shells(ksh)%center &
                            .and. ws%env%shells(ish)%center == ws%env%shells(lsh)%center) cycle
                        k0 = ws%env%shells(ksh)%bas_start; nbc = ws%env%shells(ksh)%nbas
                        l0 = ws%env%shells(lsh)%bas_start; nbd = ws%env%shells(lsh)%nbas
                        call eri_shell_quartet(ws%env, ish, jsh, ksh, lsh, q_buf, work)
                        w_q = 1.0_dp
                        if (ish == jsh) w_q = w_q * 0.5_dp
                        if (ksh == lsh) w_q = w_q * 0.5_dp
                        if (p1 == p2)   w_q = w_q * 0.5_dp
                        idx = 0
                        do kd = 1, nbd; si = l0 + kd - 1
                            do kc = 1, nbc; la = k0 + kc - 1
                                do kb = 1, nbb; nu = j0 + kb - 1
                                    do ka = 1, nba
                                        idx = idx + 1; val = w_q * q_buf(idx); if (abs(val) < 1.0e-15_dp) cycle
                                        mu = i0 + ka - 1
                                        perms(:,1)=[mu,nu,la,si]; perms(:,2)=[nu,mu,la,si]; perms(:,3)=[mu,nu,si,la]; perms(:,4)=[nu,mu,si,la]
                                        perms(:,5)=[la,si,mu,nu]; perms(:,6)=[si,la,mu,nu]; perms(:,7)=[la,si,nu,mu]; perms(:,8)=[si,la,nu,mu]
                                        do ip_perm = 1, 8
                                            pm = perms(1,ip_perm); pn = perms(2,ip_perm); pl = perms(3,ip_perm); ps_i = perms(4,ip_perm)
                                            if (ws%bas_at(pn) == ws%bas_at(ps_i) .and. .not. (ws%bas_at(pm) == ws%bas_at(pn) .and. ws%bas_at(pl) == ws%bas_at(pn))) then
                                                if (.not. ws%is_open) then; term = val * (Ptot(pn,pm)*Ptot(ps_i,pl) - 0.5_dp*Ptot(pn,pl)*Ptot(ps_i,pm))
                                                else; term = val * (Ptot(pn,pm)*Ptot(ps_i,pl) - Palpha(pn,pl)*Palpha(ps_i,pm) - Pbeta(pn,pl)*Pbeta(ps_i,pm))
                                                end if
                                                if (ws%bas_at(pn) == iA) efin2A = efin2A + term
                                                if (ws%bas_at(pn) == iB) efin2B = efin2B + term
                                            end if
                                            if (ws%bas_at(pm) == iA .and. ws%bas_at(pl) == iB) then
                                                ml = bas_to_loc(pm); nl = bas_to_loc(pn); ll = bas_to_loc(pl); sl = bas_to_loc(ps_i)
                                                if (.not. ws%is_open) then; x_tot2 = x_tot2 + val * (B_AB(ml,nl)*B_AB(ll,sl) - 0.5_dp*B_AB(ml,sl)*B_AB(ll,nl))
                                                else; x_tot2 = x_tot2 + val * (B_AB(ml,nl)*B_AB(ll,sl) - Ca_AB(ml,sl)*Ca_AB(ll,nl) - Cb_AB(ml,sl)*Cb_AB(ll,nl))
                                                end if
                                                if (ws%bas_at(pn) == iA .and. ws%bas_at(ps_i) == iB) then
                                                    tA = ws%PA_proj(pm, pn) * ws%PA_proj(pl, ps_i)
                                                    if (.not. ws%is_open) then; tB = -0.5_dp * ws%PA_proj(pm, ps_i) * ws%PA_proj(pl, pn)
                                                    else; tB = -ws%Ca_proj(pm,ps_i)*ws%Ca_proj(pl,pn) - ws%Cb_proj(pm,ps_i)*ws%Cb_proj(pl,pn)
                                                    end if
                                                    x_ov2 = x_ov2 + val*tA; x_ex2 = x_ex2 + val*tB; x_bc2 = x_bc2 + val*(tA + tB)
                                                end if
                                            end if
                                        end do
                                    end do
                                end do
                            end do
                        end do
                    end do
                end do
                deallocate(sh_sub, sp1, sp2)
                efin2A = 0.5_dp * (efin2A - mayer_sub_1c_proj(ws, iA, iB, work, q_buf))
                efin2B = 0.5_dp * (efin2B - mayer_sub_1c_proj(ws, iB, iA, work, q_buf))
            end if
            deallocate(idx_AB, B_AB); if (ws%is_open) deallocate(Ca_AB, Cb_AB)
        end if

        res%E_fin(iA,iB)    = efin1 + efin2A + efin2B;   res%E_ceca(iA,iB) = e_nuc_ab + res%E_fin(iA,iB) + x_ne + x_tot2
        res%E_over(iA,iB)   = (x_ne - xa - xb) + (x_tot2 - x_bc2)
        res%E_pen(iA,iB)    = (e_nuc_ab - res%E_ptchg(iA,iB)) + xa + xb + x_ov2
        res%E_exch(iA,iB)   = x_ex2;                     res%E_elec(iA,iB) = res%E_ptchg(iA,iB) + res%E_pen(iA,iB)
        ws%E_ceca_t2(iA,iB) = res%E_ceca(iA,iB) + res%E_kin2c(iA,iB) - res%E_fin(iA,iB)
        res%E_ptchg(iB,iA)=res%E_ptchg(iA,iB); res%E_fin(iB,iA)=res%E_fin(iA,iB); res%E_ceca(iB,iA)=res%E_ceca(iA,iB)
        res%E_over(iB,iA)=res%E_over(iA,iB);   res%E_pen(iB,iA)=res%E_pen(iA,iB); res%E_exch(iB,iA)=res%E_exch(iA,iB)
        res%E_elec(iB,iA)=res%E_elec(iA,iB);   ws%E_ceca_t2(iB,iA)=ws%E_ceca_t2(iA,iB)
        efin2_loc(iA) = efin2_loc(iA) + efin2A; efin2_loc(iB) = efin2_loc(iB) + efin2B
    end do
    !$OMP END DO
    !$OMP CRITICAL(mayer_efin2_merge)
    efin2_diag = efin2_diag + efin2_loc
    !$OMP END CRITICAL(mayer_efin2_merge)
    deallocate(q_buf, bas_to_loc, efin2_loc); call eri_work_free(work)
    !$OMP END PARALLEL

    res%min_S_eig_2c = min_eig_2c; res%E_34c_tot = 0.0_dp
    do iA = 1, ws%nat; ws%E_ceca_t2(iA, iA) = ws%E_ceca_t2(iA, iA) + efin2_diag(iA); end do
    ws%E_34c = ws%E_e2 - ws%E_ceca_t2
    do iA = 1, ws%nat; res%E_34c_tot = res%E_34c_tot + ws%E_34c(iA, iA) + sum(ws%E_34c(iA, iA+1:ws%nat)); end do
    deallocate(pair_A, pair_B, efin2_diag)
end subroutine mayer_step3_2c

! Step 4: OpenMP closed-shell EFF-AO & PCCP 2012 zero-sum ionic terms
subroutine mayer_step4_ionic(ws)
    type(mayer_ws_t), intent(inout) :: ws
    type(eri_work_t) :: work
    integer :: iA, iB, nA, nB, nhyb, i, k, ih, istat, nsh_A, np_A, p1, p2
    integer :: ish, jsh, ksh, lsh, i0, j0, k0, l0, nba, nbb, nbc, nbd, ka, kb, kc, kd, idx, mu, nu, la, si
    integer, allocatable :: sp1(:), sp2(:)
    real(dp) :: val, nrm, w_q, v
    real(dp), allocatable :: del_raw(:,:), q_buf(:), SAA(:,:), tmp(:,:), U(:,:), ev(:), Sp12(:,:), Sm12(:,:)
    real(dp), allocatable :: C_hyb(:,:), H_hyb(:,:), aloc(:,:), aloc_A(:,:), prh(:,:), HS(:,:), PSH(:,:), Mtmp(:,:)
    real(dp), allocatable :: bo_hyb(:,:), J_ion(:), Dsym(:,:,:)

    allocate(del_raw(ws%nat, ws%nat)); del_raw = 0.0_dp; ws%E_ion = 0.0_dp
    !$OMP PARALLEL PRIVATE(iA, iB, nA, nB, nhyb, i, k, ih, istat, nsh_A, np_A, p1, p2, &
    !$OMP ish, jsh, ksh, lsh, i0, j0, k0, l0, nba, nbb, nbc, nbd, ka, kb, kc, kd, idx, mu, nu, la, si, &
    !$OMP sp1, sp2, val, nrm, w_q, v, work, q_buf, SAA, tmp, U, ev, Sp12, Sm12, C_hyb, H_hyb, &
    !$OMP aloc, aloc_A, prh, HS, PSH, Mtmp, bo_hyb, J_ion, Dsym) SHARED(ws, Ptot, del_raw) NUM_THREADS(ws%n_thr)
    call eri_work_init(work, ws%env%max_L); allocate(q_buf(ws%qbuf_len))
    !$OMP DO SCHEDULE(dynamic, 1)
    do iA = 1, ws%nat
        nA = ws%at_nbas(iA); if (nA <= 0) cycle
        allocate(SAA(nA,nA), tmp(nA,nA), U(nA,nA), ev(nA), Sp12(nA,nA), Sm12(nA,nA))
        SAA = ws%S_mat(ws%at_bas(1:nA,iA), ws%at_bas(1:nA,iA)); tmp = SAA
        call diagsymat(tmp, U, ev, istat); Sp12 = 0.0_dp; Sm12 = 0.0_dp
        do k = 1, nA
            if (ev(k) > 1.0e-12_dp) then
                val = sqrt(ev(k))
                Sp12 = Sp12 + val * spread(U(:,k), 2, nA) * spread(U(:,k), 1, nA)
                Sm12 = Sm12 + (1.0_dp / val) * spread(U(:,k), 2, nA) * spread(U(:,k), 1, nA)
            end if
        end do
        tmp = matmul(matmul(Sp12, Ptot(ws%at_bas(1:nA,iA), ws%at_bas(1:nA,iA))), Sp12)
        call diagsymat(tmp, U, ev, istat); ev = ev(nA:1:-1); U = U(:, nA:1:-1)
        nhyb = 0; do i = 1, nA; if (abs(ev(i)) <= 1.0e-3_dp) exit; nhyb = i; end do
        if (nhyb > 0) then
            allocate(C_hyb(nA,nhyb), H_hyb(nA,nhyb), aloc(ws%nbas,nhyb), aloc_A(nA,nhyb), prh(nA,nhyb), &
                     HS(nhyb,nA), PSH(ws%nbas,nhyb), bo_hyb(ws%nat,nhyb), J_ion(nhyb), Dsym(nA,nA,nhyb))
            C_hyb = matmul(Sm12, U(:, 1:nhyb)); H_hyb = matmul(Sp12, U(:, 1:nhyb))
            aloc  = 0.5_dp * matmul(Ptot(1:ws%nbas, ws%at_bas(1:nA,iA)), H_hyb)
            aloc_A = 0.0_dp; prh = 0.0_dp; bo_hyb = 0.0_dp; J_ion = 0.0_dp
            do ih = 1, nhyb
                nrm = dot_product(aloc(:, ih), matmul(ws%S_mat, aloc(:, ih)))
                if (nrm > 1.0e-14_dp) then
                    aloc(:, ih) = aloc(:, ih) / sqrt(nrm); aloc_A(:, ih) = aloc(ws%at_bas(1:nA,iA), ih)
                    prh(:, ih)  = matmul(transpose(ws%A_proj(:, ws%at_bas(1:nA,iA))), aloc(:, ih))
                else
                    aloc(:, ih) = 0.0_dp
                end if
                Dsym(:,:,ih) = 0.5_dp * (spread(prh(:,ih),2,nA)*spread(aloc_A(:,ih),1,nA) + spread(aloc_A(:,ih),2,nA)*spread(prh(:,ih),1,nA))
            end do
            HS = matmul(transpose(C_hyb), SAA); PSH = matmul(ws%PS_tot(:, ws%at_bas(1:nA,iA)), C_hyb)
            do iB = 1, ws%nat
                nB = ws%at_nbas(iB); if (iB == iA .or. nB <= 0) cycle
                allocate(Mtmp(nhyb, nB)); Mtmp = matmul(HS, ws%PS_tot(ws%at_bas(1:nA,iA), ws%at_bas(1:nB,iB)))
                do ih = 1, nhyb; bo_hyb(iB, ih) = dot_product(Mtmp(ih, :), PSH(ws%at_bas(1:nB,iB), ih)); end do
                deallocate(Mtmp)
            end do
            nsh_A = ws%at_nsh(iA); np_A = nsh_A * (nsh_A + 1) / 2; allocate(sp1(np_A), sp2(np_A))
            call mayer_make_sp(ws%at_sh(1:nsh_A, iA), nsh_A, sp1, sp2)
            do p1 = 1, np_A
                ish = sp1(p1); jsh = sp2(p1); if (ws%env%Q_mat(ish, jsh) <= 1.0e-16_dp) cycle
                i0 = ws%env%shells(ish)%bas_start; nba = ws%env%shells(ish)%nbas
                j0 = ws%env%shells(jsh)%bas_start; nbb = ws%env%shells(jsh)%nbas
                do p2 = 1, p1
                    ksh = sp1(p2); lsh = sp2(p2); if (ws%env%Q_mat(ish, jsh)*ws%env%Q_mat(ksh, lsh) <= 1.0e-18_dp) cycle
                    k0 = ws%env%shells(ksh)%bas_start; nbc = ws%env%shells(ksh)%nbas
                    l0 = ws%env%shells(lsh)%bas_start; nbd = ws%env%shells(lsh)%nbas
                    call eri_shell_quartet(ws%env, ish, jsh, ksh, lsh, q_buf, work)
                    w_q = 8.0_dp
                    if (ish == jsh) w_q = w_q * 0.5_dp
                    if (ksh == lsh) w_q = w_q * 0.5_dp
                    if (p1 == p2)   w_q = w_q * 0.5_dp
                    idx = 0
                    do kd = 1, nbd; si = ws%bas_loc_at(l0 + kd - 1)
                        do kc = 1, nbc; la = ws%bas_loc_at(k0 + kc - 1)
                            do kb = 1, nbb; nu = ws%bas_loc_at(j0 + kb - 1)
                                do ka = 1, nba
                                    idx = idx + 1; v = w_q * q_buf(idx); if (abs(v) < 1.0e-15_dp) cycle
                                    mu = ws%bas_loc_at(i0 + ka - 1)
                                    J_ion = J_ion + v * Dsym(mu, nu, :) * Dsym(la, si, :)
                                end do
                            end do
                        end do
                    end do
                end do
            end do
            deallocate(sp1, sp2)
            do ih = 1, nhyb
                ws%E_ion(iA, iA) = ws%E_ion(iA, iA) - J_ion(ih) * sum(bo_hyb(:, ih))
                del_raw(iA, :)   = del_raw(iA, :)   + J_ion(ih) * bo_hyb(:, ih)
            end do
            deallocate(C_hyb, H_hyb, aloc, aloc_A, prh, HS, PSH, bo_hyb, J_ion, Dsym)
        end if
        deallocate(SAA, tmp, U, ev, Sp12, Sm12)
    end do
    !$OMP END DO
    deallocate(q_buf); call eri_work_free(work)
    !$OMP END PARALLEL

    do iA = 1, ws%nat - 1
        do iB = iA + 1, ws%nat
            val = del_raw(iA, iB) + del_raw(iB, iA); ws%E_ion(iA, iB) = val; ws%E_ion(iB, iA) = val
        end do
    end do
    deallocate(del_raw)
end subroutine mayer_step4_ionic

subroutine mayer_eda_compute(res, ierr)
    type(mayer_eda_res_t), intent(out) :: res
    integer, intent(out) :: ierr
    type(mayer_ws_t) :: ws
    integer :: err_loc, alloc_st, t_beg, t_end, ish, iA, mu, max_sh_nbas
    real(dp), allocatable :: V_tot(:,:)

    ierr = 0; call mayer_eda_free(res); ws%n_thr = max(1, nthreads); call walltime(t_beg)
    write(*,"(a)") " Initializing integral engine..."
    call eri_init(ws%env, ierr=err_loc, show_prog_in=.false.)
    if (err_loc /= 0) then
        write(*,"(a,i0)") " Error: Failed to initialize ERI engine, error code = ", err_loc
        if (err_loc == 1) write(*,"(a)") " Note: Angular momentum L > 5 (beyond h functions) is not supported"
        ierr = err_loc; return
    end if
    if (ws%env%is_prim_only .or. ws%env%nbasis /= nbasis) then
        write(*,"(a)") " Error: Contracted basis function information is required for Mayer EDA"
        call eri_free(ws%env); ierr = 10; return
    end if
    ws%nat = ncenter; ws%nbas = ws%env%nbasis; ws%nsh = ws%env%nshell
    ws%is_open = (wfntype == 1 .or. wfntype == 2 .or. wfntype == 4)
    if (ws%is_open .and. (.not. allocated(Palpha) .or. .not. allocated(Pbeta))) then
        write(*,"(a)") " Error: Open-shell density matrices (Palpha/Pbeta) are not available"
        call eri_free(ws%env); ierr = 11; return
    end if

    allocate(ws%at_nsh(ws%nat), ws%at_nbas(ws%nat), ws%bas_at(ws%nbas), ws%bas_loc_at(ws%nbas))
    ws%at_nsh = 0; ws%at_nbas = 0; ws%bas_at = 0; ws%bas_loc_at = 0; max_sh_nbas = 1
    do ish = 1, ws%nsh
        iA = ws%env%shells(ish)%center; max_sh_nbas = max(max_sh_nbas, ws%env%shells(ish)%nbas)
        if (iA >= 1 .and. iA <= ws%nat) then
            ws%at_nsh(iA) = ws%at_nsh(iA) + 1; ws%at_nbas(iA) = ws%at_nbas(iA) + ws%env%shells(ish)%nbas
        end if
    end do
    ws%qbuf_len = max_sh_nbas**4
    allocate(ws%at_sh(max(1, maxval(ws%at_nsh)), ws%nat), ws%at_bas(max(1, maxval(ws%at_nbas)), ws%nat))
    ws%at_sh = 0; ws%at_bas = 0; ws%at_nsh = 0; ws%at_nbas = 0
    do ish = 1, ws%nsh
        iA = ws%env%shells(ish)%center
        if (iA >= 1 .and. iA <= ws%nat) then
            ws%at_nsh(iA) = ws%at_nsh(iA) + 1; ws%at_sh(ws%at_nsh(iA), iA) = ish
            do mu = ws%env%shells(ish)%bas_start, ws%env%shells(ish)%bas_end
                ws%at_nbas(iA) = ws%at_nbas(iA) + 1; ws%at_bas(ws%at_nbas(iA), iA) = mu
                ws%bas_at(mu) = iA; ws%bas_loc_at(mu) = ws%at_nbas(iA)
            end do
        end if
    end do

    res%nat = ws%nat; res%nbas = ws%nbas; res%is_open = ws%is_open
    allocate(res%E_main(ws%nat,ws%nat), res%E_ceca(ws%nat,ws%nat), res%E_elec(ws%nat,ws%nat), &
             res%E_ptchg(ws%nat,ws%nat), res%E_pen(ws%nat,ws%nat), res%E_exch(ws%nat,ws%nat), &
             res%E_over(ws%nat,ws%nat), res%E_fin(ws%nat,ws%nat), res%E_kin2c(ws%nat,ws%nat), &
             res%pop_mull(ws%nat), res%q_mull(ws%nat), res%B_mayer(ws%nat,ws%nat), &
             ws%S_mat(ws%nbas,ws%nbas), ws%T_mat(ws%nbas,ws%nbas), V_tot(ws%nbas,ws%nbas), &
             ws%V_atom(ws%nbas,ws%nbas,ws%nat), ws%PS_tot(ws%nbas,ws%nbas), ws%A_proj(ws%nbas,ws%nbas), &
             ws%PA_proj(ws%nbas,ws%nbas), ws%e1c_P(ws%nat), ws%E_e1(ws%nat,ws%nat), ws%E_e2(ws%nat,ws%nat), &
             ws%E_ceca_t2(ws%nat,ws%nat), ws%E_34c(ws%nat,ws%nat), ws%E_ion(ws%nat,ws%nat), stat=alloc_st)
    if (alloc_st /= 0) then
        write(*,"(a,f8.1,a)") " Error: Insufficient memory to allocate Mayer EDA matrices (~", &
            real(ws%nbas,dp)**2 * real(ws%nat,dp) * 8.0_dp / (1024.0_dp**2), " MB)"
        call eri_free(ws%env); call mayer_eda_free(res); ierr = 12; return
    end if
    res%E_main=0; res%E_ceca=0; res%E_elec=0; res%E_ptchg=0; res%E_pen=0; res%E_exch=0
    res%E_over=0; res%E_fin=0; res%E_kin2c=0; res%pop_mull=0; res%q_mull=0; res%B_mayer=0

    write(*,"(a)") " Step 1/4: Computing 1e integrals (S, T, V_ne) and exact 4c 2e terms..."
    call eri_calc_1e_STV(ws%env, ws%S_mat, ws%T_mat, V_tot, ws%V_atom); deallocate(V_tot)
    ws%PS_tot = matmul(Ptot(1:ws%nbas, 1:ws%nbas), ws%S_mat)
    if (ws%is_open) then
        allocate(ws%PS_a(ws%nbas,ws%nbas), ws%PS_b(ws%nbas,ws%nbas), ws%Ca_proj(ws%nbas,ws%nbas), ws%Cb_proj(ws%nbas,ws%nbas))
        ws%PS_a = matmul(Palpha(1:ws%nbas,1:ws%nbas), ws%S_mat); ws%PS_b = matmul(Pbeta(1:ws%nbas,1:ws%nbas), ws%S_mat)
    else
        allocate(ws%PS_a(1,1), ws%PS_b(1,1), ws%Ca_proj(1,1), ws%Cb_proj(1,1))
        ws%PS_a = 0; ws%PS_b = 0; ws%Ca_proj = 0; ws%Cb_proj = 0
    end if
    call mayer_step1_exact(ws, res)
    write(*,"(a)") " Step 2/4: Computing atomic projectors and 1-center CECA components..."
    call mayer_step2_1c(ws, res)
    write(*,"(a)") " Step 3/4: Computing 2-center CECA & physical energy components..."
    call mayer_step3_2c(ws, res)
    if (.not. ws%is_open) then
        write(*,"(a)") " Step 4/4: Computing Effective Atomic Orbitals & ionic terms..."
        call mayer_step4_ionic(ws)
        res%E_main = res%E_ceca + ws%E_34c + ws%E_ion
    else
        write(*,"(a)") " Step 4/4: Open-shell wavefunction detected; using exact E1 decomposition"
        res%E_main = ws%E_e1
    end if
    call eri_free(ws%env); call walltime(t_end)
    write(*,"(a,i0,a)") " Mayer EDA calculation finished, wall clock time: ", max(0, t_end - t_beg), " s"
end subroutine mayer_eda_compute

subroutine mayer_unit_info(iunit, fac, ulab)
    integer, intent(in) :: iunit
    real(dp), intent(out) :: fac
    character(len=*), intent(out) :: ulab
    if (iunit == 1) then; fac = 1.0_dp; ulab = "Hartree"
    else if (iunit == 3) then; fac = au2kJ; ulab = "kJ/mol"
    else; fac = au2kcal; ulab = "kcal/mol"
    end if
end subroutine mayer_unit_info

subroutine mayer_print_sum(lbl, val_ha, iunit, fac, ulab)
    character(len=*), intent(in) :: lbl, ulab
    real(dp), intent(in) :: val_ha, fac
    integer, intent(in) :: iunit
    if (iunit == 1) then; write(*,"(a31,f14.6,a)") lbl, val_ha, " Ha"
    else;                 write(*,"(a31,f14.2,1x,a)") lbl, val_ha*fac, trim(ulab)
    end if
end subroutine mayer_print_sum

! Print primary 1-center and 2-center decomposition table (<= 73 cols)
subroutine mayer_eda_print_main(res, iunit, thr_abs, has_ref, E_ref)
    type(mayer_eda_res_t), intent(in) :: res
    integer, intent(in) :: iunit
    real(dp), intent(in) :: thr_abs, E_ref(res%nat)
    logical, intent(in) :: has_ref(res%nat)
    integer :: iA, iB, nshown
    real(dp) :: fac, sum1c, sum2c, sum_prom, sum_ref, rij, val_u
    character(len=12) :: ulab
    character(len=20) :: s_thr, s_ext
    logical :: any_ref, all_ref
    external :: menutitle

    call mayer_unit_info(iunit, fac, ulab)
    any_ref = any(has_ref); all_ref = all(has_ref); write(*,*)
    if (.not. res%is_open) then; call menutitle("Mayer EDA (CECA + 3/4-center + ionic)", 8, 1)
    else; call menutitle("Mayer EDA: Exact E1 (open-shell)", 8, 1)
    end if

    write(*,"(a)") " One-center (atomic) components:"
    s_ext = ""
    if (any_ref) then
        if (iunit == 1) then; write(s_ext, "(1x,a13)") "dE_p (Ha)"
        else;                 write(s_ext, "(1x,a15)") "dE_p ("//trim(ulab)//")"
        end if
    end if
    if (iunit == 1) then; write(*,"(1x,a7,2x,a9,1x,a8,1x,a16,a)") "Atom", "Pop(Mull)", "q(Mull)", "E_A (Ha)", trim(s_ext)
    else;                 write(*,"(1x,a7,2x,a9,1x,a8,1x,a16,a)") "Atom", "Pop(Mull)", "q(Mull)", "E_A ("//trim(ulab)//")", trim(s_ext)
    end if
    sum1c = 0.0_dp; sum_prom = 0.0_dp; sum_ref = 0.0_dp
    do iA = 1, res%nat
        sum1c = sum1c + res%E_main(iA, iA); s_ext = ""
        if (any_ref .and. has_ref(iA)) then
            sum_prom = sum_prom + (res%E_main(iA, iA) - E_ref(iA)); sum_ref = sum_ref + E_ref(iA)
            if (iunit == 1) then; write(s_ext, "(1x,f13.6)") res%E_main(iA, iA) - E_ref(iA)
            else;                 write(s_ext, "(1x,f15.2)") (res%E_main(iA, iA) - E_ref(iA))*fac
            end if
        else if (any_ref) then
            if (iunit == 1) then; write(s_ext, "(1x,a13)") "N/A"
            else;                 write(s_ext, "(1x,a15)") "N/A"
            end if
        end if
        if (iunit == 1) then
            write(*,"(1x,i4,'(',a2,')',1x,f9.4,1x,f8.4,1x,f13.6,a)") iA, a(iA)%name, res%pop_mull(iA), res%q_mull(iA), res%E_main(iA, iA), trim(s_ext)
        else
            write(*,"(1x,i4,'(',a2,')',1x,f9.4,1x,f8.4,1x,f14.2,a)") iA, a(iA)%name, res%pop_mull(iA), res%q_mull(iA), res%E_main(iA, iA)*fac, trim(s_ext)
        end if
    end do

    write(*,*)
    if (thr_abs > 0.0_dp) then
        if (iunit == 1) then; write(s_thr, "(f12.6)") thr_abs
        else;                 write(s_thr, "(f12.2)") thr_abs
        end if
        write(*,"(a)") " Two-center (diatomic) components (|E_AB| >= " // trim(adjustl(s_thr)) // " " // trim(ulab) // "):"
    else
        write(*,"(a)") " Two-center (diatomic) components (all pairs):"
    end if
    if (iunit == 1) then; write(*,"(1x,a8,3x,a8,1x,a8,1x,a9,1x,a13)") "Atom A", "Atom B", "R (Ang)", "Mayer BO", "E_AB (Ha)"
    else;                 write(*,"(1x,a8,3x,a8,1x,a8,1x,a9,3x,a15)") "Atom A", "Atom B", "R (Ang)", "Mayer BO", "E_AB ("//trim(ulab)//")"
    end if
    sum2c = 0.0_dp; nshown = 0
    do iA = 1, res%nat - 1
        do iB = iA + 1, res%nat
            sum2c = sum2c + res%E_main(iA, iB); val_u = res%E_main(iA, iB) * fac
            if (abs(val_u) >= thr_abs) then
                nshown = nshown + 1
                rij = sqrt((a(iA)%x-a(iB)%x)**2 + (a(iA)%y-a(iB)%y)**2 + (a(iA)%z-a(iB)%z)**2) * b2a
                if (iunit == 1) then
                    write(*,"(1x,i4,'(',a2,')',' - ',i4,'(',a2,')',1x,f8.4,1x,f9.4,1x,f13.6)") iA, a(iA)%name, iB, a(iB)%name, rij, res%B_mayer(iA, iB), res%E_main(iA, iB)
                else
                    write(*,"(1x,i4,'(',a2,')',' - ',i4,'(',a2,')',1x,f8.4,1x,f9.4,1x,f15.2)") iA, a(iA)%name, iB, a(iB)%name, rij, res%B_mayer(iA, iB), val_u
                end if
            end if
        end do
    end do
    if (nshown == 0) write(*,"(a)") "   (No atom pairs exceed the current print threshold)"
    write(*,*)
    call mayer_print_sum(" Sum of 1-center components:   ", sum1c, iunit, fac, ulab)
    call mayer_print_sum(" Sum of 2-center components:   ", sum2c, iunit, fac, ulab)
    call mayer_print_sum(" Total (1-center + 2-center):  ", sum1c + sum2c, iunit, fac, ulab)
    if (all_ref) then
        call mayer_print_sum(" Sum of free-atom references:  ", sum_ref, iunit, fac, ulab)
        call mayer_print_sum(" Total atomic promotion dE_p:  ", sum_prom, iunit, fac, ulab)
        call mayer_print_sum(" Total binding (dE_p + 2c):    ", sum_prom + sum2c, iunit, fac, ulab)
    end if
end subroutine mayer_eda_print_main

! Print CECA two-center physical breakdown (<= 78 cols)
subroutine mayer_eda_print_phys(res, iunit, thr_abs)
    type(mayer_eda_res_t), intent(in) :: res
    integer, intent(in) :: iunit
    real(dp), intent(in) :: thr_abs
    integer :: iA, iB, nshown
    real(dp) :: fac, s_el, s_pt, s_pn, s_ex, s_ov, s_fn, s_cc, s_kn, max_t
    character(len=12) :: ulab
    character(len=16) :: plbl
    external :: menutitle

    call mayer_unit_info(iunit, fac, ulab)
    s_el = 0; s_pt = 0; s_pn = 0; s_ex = 0; s_ov = 0; s_fn = 0; s_cc = 0; s_kn = 0; nshown = 0
    write(*,*); call menutitle("CECA Two-Center Physical Breakdown (" // trim(ulab) // ")", 8, 1)
    write(*,"(a)") " E_CECA(AB) = Elec(PtChg + Pen) + Exch + Over + FinBas"
    if (iunit == 1) then; write(*,"(1x,a13,5a11)") "Pair         ", "CECA", "Elec", "Exch", "Over", "FinBas"
    else;                 write(*,"(1x,a13,7a9)")  "Pair         ", "CECA", "Elec", "PtChg", "Pen", "Exch", "Over", "FinBas"
    end if
    do iA = 1, res%nat - 1
        do iB = iA + 1, res%nat
            s_el=s_el+res%E_elec(iA,iB); s_pt=s_pt+res%E_ptchg(iA,iB); s_pn=s_pn+res%E_pen(iA,iB); s_ex=s_ex+res%E_exch(iA,iB)
            s_ov=s_ov+res%E_over(iA,iB); s_fn=s_fn+res%E_fin(iA,iB);   s_cc=s_cc+res%E_ceca(iA,iB); s_kn=s_kn+res%E_kin2c(iA,iB)
            max_t = max(abs(res%E_ceca(iA,iB)), abs(res%E_elec(iA,iB)), abs(res%E_exch(iA,iB)), abs(res%E_over(iA,iB))) * fac
            if (max_t >= thr_abs) then
                nshown = nshown + 1
                write(plbl, "(i0,'(',a,')-',i0,'(',a,')')") iA, trim(a(iA)%name), iB, trim(a(iB)%name)
                if (iunit == 1) then
                    write(*,"(1x,a13,5f11.6)") plbl(1:13), res%E_ceca(iA,iB), res%E_elec(iA,iB), res%E_exch(iA,iB), res%E_over(iA,iB), res%E_fin(iA,iB)
                else
                    write(*,"(1x,a13,7f9.2)") plbl(1:13), res%E_ceca(iA,iB)*fac, res%E_elec(iA,iB)*fac, res%E_ptchg(iA,iB)*fac, &
                        res%E_pen(iA,iB)*fac, res%E_exch(iA,iB)*fac, res%E_over(iA,iB)*fac, res%E_fin(iA,iB)*fac
                end if
            end if
        end do
    end do
    if (nshown == 0) then
        write(*,"(a)") "   (No atom pairs exceed the current print threshold)"
    else if (iunit == 1) then
        write(*,"(/,a)") " Electrostatic decomposition (Elec = PtChg + Pen, Hartree):"
        write(*,"(1x,a13,3a11)") "Pair         ", "Elec", "PtChg", "Pen"
        do iA = 1, res%nat - 1
            do iB = iA + 1, res%nat
                if (max(abs(res%E_ceca(iA,iB)), abs(res%E_elec(iA,iB)), abs(res%E_exch(iA,iB)), abs(res%E_over(iA,iB))) >= thr_abs) then
                    write(plbl, "(i0,'(',a,')-',i0,'(',a,')')") iA, trim(a(iA)%name), iB, trim(a(iB)%name)
                    write(*,"(1x,a13,3f11.6)") plbl(1:13), res%E_elec(iA,iB), res%E_ptchg(iA,iB), res%E_pen(iA,iB)
                end if
            end do
        end do
    end if
    write(*,"(1x,76('-'))")
    if (iunit == 1) then
        write(*,"(a,f11.6,a,f11.6,a,f10.6,a,f10.6,a)") " Sum(2c): CECA=", s_cc, " Elec=", s_el, " (PtChg=", s_pt, ",Pen=", s_pn, ")"
        write(*,"(a,f11.6,a,f11.6,a,f10.6,a,f10.6)")   "          Exch=", s_ex, " Over=", s_ov, " FinBas=", s_fn, " Kin2c=", s_kn
    else
        write(*,"(a,f10.2,a,f10.2,a,f9.2,a,f10.2,a)")  " Sum(2c): CECA=", s_cc*fac, " Elec=", s_el*fac, " (PtChg=", s_pt*fac, ", Pen=", s_pn*fac, ")"
        write(*,"(a,f10.2,a,f10.2,a,f9.2,a,f10.2)")    "          Exch=", s_ex*fac, " Over=", s_ov*fac, " FinBas=", s_fn*fac, " Kin-2c=", s_kn*fac
    end if
end subroutine mayer_eda_print_phys

! Interactive free-atom reference energies by element
subroutine mayer_eda_set_refs(res, has_ref, E_ref)
    type(mayer_eda_res_t), intent(in) :: res
    logical, intent(inout) :: has_ref(res%nat)
    real(dp), intent(inout) :: E_ref(res%nat)
    integer :: isel, iA, k, n_uniq, iz, ierr, uniq_Z(res%nat), uniq_cnt(res%nat)
    real(dp) :: e_val
    logical :: found
    character(len=120) :: inp_line
    external :: menutitle

    write(*,*); call menutitle("Set Free-Atom Reference Energies", 10, 1)
    write(*,"(a)") " If set, atomic promotion (dE_p) and total binding energies will be shown"
    if (any(has_ref)) then
        write(*,"(a)") " 0 Return"
        write(*,"(a)") " 1 Edit free-atom energies by element (in Hartree)"
        write(*,"(a)") " 2 Clear current free-atom reference energies"
        read(*,*,iostat=ierr) isel
        if (ierr /= 0 .or. isel == 0) return
        if (isel == 2) then
            has_ref = .false.; E_ref = 0.0_dp
            write(*,"(a)") " All free-atom reference energies have been cleared"; return
        end if
        if (isel /= 1) return
    end if
    n_uniq = 0
    do iA = 1, res%nat
        iz = a(iA)%index; found = .false.
        do k = 1, n_uniq
            if (uniq_Z(k) == iz) then; uniq_cnt(k) = uniq_cnt(k) + 1; found = .true.; exit; end if
        end do
        if (.not. found) then; n_uniq = n_uniq + 1; uniq_Z(n_uniq) = iz; uniq_cnt(n_uniq) = 1; end if
    end do
    write(*,"(a)") " Input free-atom energy in Hartree per element (press ENTER to keep/skip):"
    do k = 1, n_uniq
        iz = uniq_Z(k); found = .false.; e_val = 0.0_dp
        do iA = 1, res%nat
            if (a(iA)%index == iz) then; found = has_ref(iA); e_val = E_ref(iA); exit; end if
        end do
        if (found) then; write(*,"('  Element ',a,' (Z=',i0,', ',i0,' atom(s), current = ',f12.6,' Ha):')") trim(ind2name(iz)), iz, uniq_cnt(k), e_val
        else;            write(*,"('  Element ',a,' (Z=',i0,', ',i0,' atom(s), current = unset):')") trim(ind2name(iz)), iz, uniq_cnt(k)
        end if
        read(*,"(a)") inp_line
        if (len_trim(inp_line) > 0) then
            read(inp_line, *, iostat=ierr) e_val
            if (ierr == 0) then; where (a(1:res%nat)%index == iz); has_ref = .true.; E_ref = e_val; end where
            else; write(*,"(a)") "  Warning: Invalid number, skipped"
            end if
        end if
    end do
    write(*,"(a,i0,a,i0,a)") " Free-atom reference energies are now set for ", count(has_ref), " / ", res%nat, " atoms"
end subroutine mayer_eda_set_refs

! Interactive fragment-based Mayer EDA (intra/inter + CECA physical breakdown)
subroutine mayer_eda_frag(res, nfrag, frag_of_atom, iunit, has_ref, E_ref)
    type(mayer_eda_res_t), intent(in) :: res
    integer, intent(inout) :: nfrag, frag_of_atom(res%nat)
    integer, intent(in) :: iunit
    logical, intent(in) :: has_ref(res%nat)
    real(dp), intent(in) :: E_ref(res%nat)
    integer :: isel, iF, jF, iA, iB, k, n_in, ierr, n_unass
    integer, allocatable :: tmp_arr(:), f_nat(:)
    real(dp) :: fac, tot_intra, tot_inter, e_ref_F, bo_IJ, f_el, f_pt, f_pn, f_ex, f_ov, f_fn
    real(dp), allocatable :: f_1c(:), f_2c(:), f_tot(:), f_inter(:,:), f_q(:)
    character(len=2000) :: line_str
    character(len=12) :: ulab
    external :: menutitle

    call mayer_unit_info(iunit, fac, ulab); isel = 1
    if (nfrag >= 2) then
        write(*,*); call menutitle("Fragment-Based Mayer EDA", 10, 1)
        write(*,"(a,i0,a)") " Current fragment definition: ", nfrag, " fragments defined"
        write(*,"(a)") " 0 Return"
        write(*,"(a)") " 1 Define new fragments interactively"
        write(*,"(a)") " 2 Print fragment EDA with current definition"
        read(*,*,iostat=ierr) isel
        if (ierr /= 0 .or. isel == 0) return
    end if
    if (isel == 1) then
        write(*,"(a,i0,a)") " How many fragments to define? (2 .. ", res%nat, ", 0 = cancel):"
        read(*,*,iostat=ierr) nfrag
        if (ierr /= 0 .or. nfrag < 2 .or. nfrag > res%nat) then
            if (nfrag /= 0) write(*,"(a)") " Error: Invalid number of fragments"
            nfrag = 0; frag_of_atom = 0; return
        end if
        frag_of_atom = 0
        do iF = 1, nfrag
            if (iF < nfrag) then; write(*,"(a,i0,a)") " Input atom indices for fragment ", iF, " (e.g. 1,3-6,8):"
            else;                 write(*,"(a,i0,a)") " Input atom indices for fragment ", iF, " (ENTER or 'rest' = remaining atoms):"
            end if
            read(*,"(a)") line_str; line_str = adjustl(line_str)
            if (iF == nfrag .and. (len_trim(line_str) == 0 .or. trim(line_str) == "rest" .or. trim(line_str) == "REST")) then
                where (frag_of_atom == 0) frag_of_atom = iF
            else
                call str2arr(trim(line_str), n_in); if (n_in <= 0) cycle
                allocate(tmp_arr(n_in)); call str2arr(trim(line_str), n_in, tmp_arr)
                do k = 1, n_in
                    if (tmp_arr(k) >= 1 .and. tmp_arr(k) <= res%nat) frag_of_atom(tmp_arr(k)) = iF
                end do
                deallocate(tmp_arr)
            end if
        end do
        n_unass = count(frag_of_atom == 0)
        if (n_unass > 0) write(*,"(a,i0,a)") " Warning: ", n_unass, " atoms are unassigned; fragment sums will not equal total energy"
    else if (isel /= 2) then
        return
    end if

    allocate(f_nat(nfrag), f_1c(nfrag), f_2c(nfrag), f_tot(nfrag), f_inter(nfrag, nfrag), f_q(nfrag))
    f_nat = 0; f_1c = 0; f_2c = 0; f_inter = 0; f_q = 0
    do iA = 1, res%nat
        iF = frag_of_atom(iA)
        if (iF >= 1 .and. iF <= nfrag) then
            f_nat(iF) = f_nat(iF) + 1; f_1c(iF) = f_1c(iF) + res%E_main(iA,iA); f_q(iF) = f_q(iF) + res%q_mull(iA)
            do iB = iA + 1, res%nat
                jF = frag_of_atom(iB)
                if (jF == iF) then; f_2c(iF) = f_2c(iF) + res%E_main(iA, iB)
                else if (jF >= 1 .and. jF <= nfrag) then
                    f_inter(min(iF,jF), max(iF,jF)) = f_inter(min(iF,jF), max(iF,jF)) + res%E_main(iA, iB)
                end if
            end do
        end if
    end do
    f_tot = f_1c + f_2c; tot_intra = sum(f_tot); tot_inter = sum(f_inter)

    write(*,*); call menutitle("Fragment-Based Mayer EDA (" // trim(ulab) // ")", 10, 1)
    write(*,"(a,a,a)") " Intra-fragment energies (E_F = E_1c + E_2c; unit: ", trim(ulab), "):"
    if (iunit == 1) then; write(*,"(1x,a4,1x,a4,1x,a8,3(1x,a13))") "Frag", "nAtm", "q(Mull)", "E_1c (Ha)", "E_2c (Ha)", "E_F (Ha)"
    else;                 write(*,"(1x,a4,1x,a4,1x,a8,3(1x,a14))") "Frag", "nAtm", "q(Mull)", "E_1c", "E_2c", "E_F"
    end if
    do iF = 1, nfrag
        if (iunit == 1) then; write(*,"(1x,i4,1x,i4,1x,f8.4,3(1x,f13.6))") iF, f_nat(iF), f_q(iF), f_1c(iF), f_2c(iF), f_tot(iF)
        else;                 write(*,"(1x,i4,1x,i4,1x,f8.4,3(1x,f14.2))") iF, f_nat(iF), f_q(iF), f_1c(iF)*fac, f_2c(iF)*fac, f_tot(iF)*fac
        end if
        if (f_nat(iF) > 0 .and. all(has_ref .or. frag_of_atom /= iF)) then
            e_ref_F = sum(E_ref, mask=(frag_of_atom == iF))
            if (iunit == 1) then; write(*,"(a,i3,a,f13.6,1x,a)") "       (Frag", iF, " energy rel. to free atoms:", f_tot(iF) - e_ref_F, trim(ulab)//")"
            else;                 write(*,"(a,i3,a,f12.2,1x,a)") "       (Frag", iF, " energy rel. to free atoms:", (f_tot(iF) - e_ref_F)*fac, trim(ulab)//")"
            end if
        end if
    end do

    write(*,"(/,a)") " Inter-fragment interaction energies E_{IJ} = sum_{A in I, B in J} E_AB:"
    if (iunit == 1) then; write(*,"(1x,a13,a11,a14)") "Frag I-Frag J", "Mayer BO", "E_IJ (Ha)"
    else;                 write(*,"(1x,a13,a11,a16)") "Frag I-Frag J", "Mayer BO", "E_IJ ("//trim(ulab)//")"
    end if
    do iF = 1, nfrag - 1
        do jF = iF + 1, nfrag
            bo_IJ = 0.0_dp
            do iA = 1, res%nat
                if (frag_of_atom(iA) == iF) bo_IJ = bo_IJ + sum(res%B_mayer(iA, :), mask=(frag_of_atom == jF))
            end do
            if (iunit == 1) then; write(*,"(1x,i4,'  -  ',i4,f11.4,f14.6)") iF, jF, bo_IJ, f_inter(iF, jF)
            else;                 write(*,"(1x,i4,'  -  ',i4,f11.4,f16.2)") iF, jF, bo_IJ, f_inter(iF, jF)*fac
            end if
        end do
    end do
    write(*,*)
    call mayer_print_sum(" Sum of intra-fragment:        ", tot_intra, iunit, fac, ulab)
    call mayer_print_sum(" Sum of inter-fragment:        ", tot_inter, iunit, fac, ulab)
    call mayer_print_sum(" Total (intra + inter):        ", tot_intra + tot_inter, iunit, fac, ulab)

    write(*,"(/,a,a,a)") " Inter-fragment CECA physical breakdown (unit: ", trim(ulab), "):"
    write(*,"(1x,a7,6a11)") "Pair", "Elec", "PtChg", "Pen", "Exch", "Over", "FinBas"
    do iF = 1, nfrag - 1
        do jF = iF + 1, nfrag
            f_el = 0; f_pt = 0; f_pn = 0; f_ex = 0; f_ov = 0; f_fn = 0
            do iA = 1, res%nat
                if (frag_of_atom(iA) /= iF) cycle
                f_el = f_el + sum(res%E_elec(iA,:),  mask=(frag_of_atom == jF))
                f_pt = f_pt + sum(res%E_ptchg(iA,:), mask=(frag_of_atom == jF))
                f_pn = f_pn + sum(res%E_pen(iA,:),   mask=(frag_of_atom == jF))
                f_ex = f_ex + sum(res%E_exch(iA,:),  mask=(frag_of_atom == jF))
                f_ov = f_ov + sum(res%E_over(iA,:),  mask=(frag_of_atom == jF))
                f_fn = f_fn + sum(res%E_fin(iA,:),   mask=(frag_of_atom == jF))
            end do
            if (iunit == 1) then; write(*,"(1x,i3,'-',i3,6f11.6)") iF, jF, f_el, f_pt, f_pn, f_ex, f_ov, f_fn
            else;                 write(*,"(1x,i3,'-',i3,6f11.2)") iF, jF, f_el*fac, f_pt*fac, f_pn*fac, f_ex*fac, f_ov*fac, f_fn*fac
            end if
        end do
    end do
    deallocate(f_nat, f_1c, f_2c, f_tot, f_inter, f_q)
end subroutine mayer_eda_frag

end module EDA_Mayer_mod


!==============================================================================
! Interactive interface for Mayer's Chemical Energy Component Analysis
! (Subfunction 5 of Main Function 21)
!==============================================================================
subroutine EDA_Mayer
use defvar
use util
use eri_mod, only: dp
use EDA_Mayer_mod
implicit none

type(mayer_eda_res_t) :: res
integer :: ierr, isel, isch, iunit, nfrag, n_ecp
real(dp) :: thr_abs
character(len=12) :: ulab
logical, allocatable :: has_ref(:)
real(dp), allocatable :: E_ref(:)
integer, allocatable :: frag_of_atom(:)
external :: menutitle

if (ifPBC > 0 .or. ncenter < 2 .or. .not. allocated(CObasa) .or. .not. allocated(Ptot) .or. nbasis <= 0) then
    if (ifPBC > 0) then; write(*,"(a)") " Error: Mayer energy decomposition does not support periodic systems!"
    else if (ncenter < 2) then; write(*,"(a)") " Error: At least 2 atoms are required for Mayer energy decomposition!"
    else; write(*,"(a)") " Error: The input file does not contain contracted basis function information! " // &
        "Please use .fch/.fchk/.molden/.mwfn/.gms input files (see Section 2.5 of manual)"
    end if
    write(*,"(a)") " Press ENTER button to return"; read(*,*); return
end if

write(*,*); call menutitle("Mayer's Hilbert-Space Energy Decomposition Analysis", 6, 1)
write(*,"(a)") " Ref.: I. Mayer, Phys. Chem. Chem. Phys., 14, 337 (2012)"
if (wfntype == 3 .or. wfntype == 4) write(*,"(a)") " Warning: Multiconfigurational wavefunction detected. " // &
    "Mayer EDA evaluates the single-determinant HF energy functional from the 1-RDM"
n_ecp = count(a(1:ncenter)%index > 0 .and. abs(a(1:ncenter)%charge - real(a(1:ncenter)%index, dp)) > 1.0e-3_dp)
if (nEDFprims > 0 .or. n_ecp > 0) then
    write(*,"(a)") " Warning: Pseudopotential (ECP/EDF) or non-integer nuclear charge detected. " // &
    "Standard Mayer EDA evaluates all-electron Coulomb/exchange terms using effective nuclear charges without ECP core-potential integrals"
    write(*,*) "Press ENTER button to continue"
    read(*,*)
end if
write(*,"(a)") " Note: For DFT wavefunctions, the HF energy functional of the KS orbitals is decomposed. Best suited for compact/moderate basis sets"
write(*,*)

call mayer_eda_compute(res, ierr)
if (ierr /= 0) then; write(*,"(a)") " Press ENTER to return"; read(*,*); return; end if
if (res%min_S_eig_1c < 1.0e-5_dp .or. res%min_S_eig_2c < 1.0e-5_dp) then
    write(*,"(a,es10.2,a,es10.2,a)") " Warning: Near-linear dependence detected in atomic/diatomic overlap " // &
        "(min_eig(1c) =", res%min_S_eig_1c, ", min_eig(2c) =", res%min_S_eig_2c, &
        "). Hilbert-space CECA may lose numerical/chemical stability with diffuse basis sets"
end if

write(*,*); call menutitle("Total Energy Summary (Hartree)", 10, 1)
write(*,"(a,f14.6,a)") " Total HF-functional energy: ", res%E_tot, " Ha"
write(*,"(a,f14.6,a,f14.6,a)") "   E_nuc =", res%E_nuc, " Ha,  E_1e =", res%E_1e, " Ha"
write(*,"(a,f14.6,a,f14.6,a)") "   E_T   =", res%E_T,   " Ha,  E_V  =", res%E_V,  " Ha"
write(*,"(a,f14.6,a,f14.6,a)") "   E_J   =", res%E_J_tot, " Ha,  E_K  =", res%E_K_tot, " Ha"
write(*,"(a,f13.6,a,f10.2,a)") "   Remaining 3/4-center =", res%E_34c_tot, " Ha (", res%E_34c_tot * au2kcal, " kcal/mol)"

allocate(has_ref(res%nat), E_ref(res%nat), frag_of_atom(res%nat))
has_ref = .false.; E_ref = 0.0_dp; frag_of_atom = 0; nfrag = 0; iunit = 2; thr_abs = 0.5_dp
call mayer_eda_print_main(res, iunit, thr_abs, has_ref, E_ref)

do
    if (iunit == 1) then; ulab = "Hartree"
    else if (iunit == 3) then; ulab = "kJ/mol"
    else; ulab = "kcal/mol"
    end if
    write(*,*)
    write(*,"(a,a)") " -2 Toggle energy unit, current: ", trim(ulab)
    if (iunit == 1) then; write(*,"(a,f10.6,1x,a)") " -1 Set print threshold for pairwise terms, current:", thr_abs, trim(ulab)
    else;                 write(*,"(a,f8.2,1x,a)")  " -1 Set print threshold for pairwise terms, current:", thr_abs, trim(ulab)
    end if
    write(*,"(a)") "  0 Return"
    write(*,"(a)") "  1 Print atomic and diatomic energy decomposition"
    write(*,"(a)") "  2 Print CECA two-center physical breakdown"
    write(*,"(a,i0,a,i0,a)") "  3 Set optional free-atom reference energies (", count(has_ref), "/", res%nat, " set)"
    write(*,"(a)") "  4 Fragment-based Mayer EDA (intra- and inter-fragment analysis)"
    read(*,*,iostat=ierr) isel; if (ierr /= 0) cycle
    if (isel == 0) then; exit
    else if (isel == -2) then
        write(*,"(a)") " Select energy unit:  1 = Hartree,  2 = kcal/mol,  3 = kJ/mol"
        read(*,*,iostat=ierr) isch
        if (ierr == 0 .and. isch >= 1 .and. isch <= 3) then
            iunit = isch
            if (iunit == 1) then; thr_abs = 0.001_dp
            else if (iunit == 2) then; thr_abs = 0.5_dp
            else; thr_abs = 2.0_dp
            end if
        end if
    else if (isel == -1) then
        write(*,"(a,a,a)") " Input minimum |E_AB| to display (in ", trim(ulab), ", 0 = show all pairs):"
        read(*,*,iostat=ierr) thr_abs; if (ierr /= 0 .or. thr_abs < 0.0_dp) thr_abs = 0.0_dp
    else if (isel == 1) then; call mayer_eda_print_main(res, iunit, thr_abs, has_ref, E_ref)
    else if (isel == 2) then; call mayer_eda_print_phys(res, iunit, thr_abs)
    else if (isel == 3) then; call mayer_eda_set_refs(res, has_ref, E_ref)
    else if (isel == 4) then; call mayer_eda_frag(res, nfrag, frag_of_atom, iunit, has_ref, E_ref)
    end if
end do
deallocate(has_ref, E_ref, frag_of_atom); call mayer_eda_free(res)
end subroutine EDA_Mayer
