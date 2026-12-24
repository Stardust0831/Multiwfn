!---------------------------------------------------------------------
!-------- Interface of various delocalization and aromaticity analyses
!---------------------------------------------------------------------
subroutine deloc_aromat
implicit real*8 (a-h,o-z)
character c80tmp*80
do while(.true.)
	write(*,*)
	write(*,*) "   ================ Delocalization and aromaticity analyses ==============="
    write(*,*) " 0 Return to main menu"
    write(*,*) " 1 Multicenter bond order"
    write(*,*) "-1 Multicenter bond order in NAO basis"
    write(*,*) " 2 AV1245 index"
    write(*,*) " 3 Iso-chemical shielding surface (ICSS)"
    write(*,*) " 4 NICS_ZZ for non-planar or tilted system"
    write(*,*) " 5 ELF-sigma/pi and LOL-sigma/pi"
    write(*,*) " 6 Harmonic oscillator measure of aromaticity (HOMA) and Bird indices"
    write(*,*) " 6a HOMAc (reparameterized HOMA)   6b HOMER (HOMA for excited states)"
    write(*,*) " 7 Shannon aromaticity index"
    write(*,*) " 8 Para-delocalization index (PDI)"
    write(*,*) " 9 Aromatic fluctuation index (FLU) and FLU-pi"
    write(*,*) "10 Para linear response index (PLR)"
    write(*,*) "11 Information-theoretic (ITA) aromaticity index"
    write(*,*) "12 Properties of ring critical point"
    write(*,*) "13 NICS-1D scan curve map, integral NICS (INICS) and FiPC-NICS"
    write(*,*) "14 NICS-2D scan plane map"
    write(*,*) "15 Anisotropy of the induced current density (AICD) analysis"
    read(*,"(a)") c80tmp
    if (c80tmp=="6a") then
		call HOMA_reparm(1)
    else if (c80tmp=="6b") then
		call HOMA_reparm(2)
    else
		read(c80tmp,*) isel
		if (isel==0) then
			return
		else if (isel==1) then
			call ask_Sbas_PBC
			call multicenter(2)
		else if (isel==-1) then
			call multicenterNAO
		else if (isel==2) then
			call AV1245
		else if (isel==3) then
			call ICSS
		else if (isel==4) then
			call NICS_ZZ
		else if (isel==5) then
			write(*,"(a)") " Multiwfn is able to analyze ELF-sigma/pi and LOL-sigma/pi in different ways, such as plotting plane and isosurface maps, &
			&performing topology analysis to obtain bifurcation value, etc., which rely on different main functions. Please check &
			&Section 4.4.9, 4.5.3 and 4.100.22 of manunal for example of realizing these analyses."
			write(*,*) "Press ENTER button to continue"
			read(*,*)
		else if (isel==6) then
			call HOMA_Bird
		else if (isel==7) then
			write(*,"(a)") " To realize this analysis, you should use topology analysis module (main function 2), see Section 3.14.6 of manual &
			&for introduction and Section 4.2.1 for practical example."
			write(*,*) "Press ENTER button to continue"
			read(*,*)
		else if (isel==8) then
			write(*,"(a)") " To realize this analysis, you should use fuzzy analysis module (main function 15), see Section 3.18.6 of manual &
			&for introduction and Section 4.15.2 for practical example."
			write(*,*) "Press ENTER button to continue"
			read(*,*)
		else if (isel==9) then
			write(*,"(a)") " To realize this analysis, you should use fuzzy analysis module (main function 15), see Section 3.18.7 of manual &
			&for introduction and Section 4.15.2 for practical example."
			write(*,*) "Press ENTER button to continue"
			read(*,*)
		else if (isel==10) then
			write(*,"(a)") " To realize this analysis, you should use fuzzy analysis module (main function 15), see Section 3.18.9 of manual &
			&for introduction and Section 4.15.2 for practical example."
			write(*,*) "Press ENTER button to continue"
			read(*,*)
		else if (isel==11) then
			write(*,"(a)") " To realize this analysis, you should use fuzzy analysis module (main function 15), see Section 3.18.11 of manual for detail."
			write(*,*) "Press ENTER button to continue"
			read(*,*)
		else if (isel==12) then
			write(*,"(a)") " To realize this analysis, you should use topology analysis module (main function 2), see Section 3.14.6 of manual &
			&for introduction and Section 4.2.1 for practical example."
			write(*,*) "Press ENTER button to continue"
			read(*,*)
		else if (isel==13) then
			call NICS_1D
		else if (isel==14) then
			call study2dim(1,0,0)
		else if (isel==15) then
			call AICD
		end if
    end if
end do
end subroutine




!------------------------------------------------------------
!---------- Iso-chemical shielding surfaces (ICSS) ----------
!------------------------------------------------------------
subroutine ICSS
use defvar
use util
use GUI
implicit real*8 (a-h,o-z)
character c200tmp*200,gauinpfile*200,gauoutfile*200,selectyn,suffix*4
character,allocatable :: gauinpcontent(:)*79

write(*,*) "Citation of ICSS: J. Chem. Soc. Perkin Trans. 2, 2001, 1893"
write(*,*) "Citation of ICSS_XX/YY/ZZ and ICSS_ani:"
write(*,*) "Carbon, 165, 468 (2020) DOI: 10.1016/j.carbon.2020.04.099"

!Set grid for calculating NICS
aug3D=12
call setgrid(0,itmp)
numbqper=NICSnptlim-ncenter
write(*,"(' The number of Bq per batch:',i10)") numbqper
write(*,"(' The number of center per file (NICSnptlim in settings.ini):',i10)") NICSnptlim
npttot=nx*ny*nz
nfile=ceiling(dfloat(npttot)/numbqper)
!Generate Gaussian input file
write(*,*)
write(*,*) "If skip generating Gaussian input file of NMR task? (y/n)"
read(*,*) selectyn
if (selectyn=='n'.or.selectyn=='N') then
    if (ifiletype==12) then
        write(*,"(a)") " Note: The file loaded when Multiwfn boots up is regarded as template Gaussian input file"
        gauinpfile=filename
    else
	    write(*,*) "Input the path of template Gaussian input file, e.g. C:\ltwd.gjf"
	    do while(.true.)
		    read(*,"(a)") gauinpfile
		    inquire(file=gauinpfile,exist=alive)
		    if (alive) exit
		    write(*,*) "Error: Cannot find corresponding files, input again"
	    end do
    end if
	open(10,file=gauinpfile,status="old")
	numgauline=totlinenum(10,2)
	allocate(gauinpcontent(numgauline))
	numblank=0
	iendcoord=numgauline !Which line is the last line recording coordinates
	do i=1,numgauline
		read(10,"(a)") gauinpcontent(i)
		if (gauinpcontent(i)==" ") then
			numblank=numblank+1
			if (numblank==3) iendcoord=i-1
		end if
		if (index(gauinpcontent(i),'#')/=0) then
			if (index(gauinpcontent(i),'nmr')==0.and.index(gauinpcontent(i),'NMR')==0) gauinpcontent(i)=trim(gauinpcontent(i))//" NMR"
			if (index(gauinpcontent(i),'conn')==0) gauinpcontent(i)=trim(gauinpcontent(i))//" geom=connectivity"
		end if
	end do
	close(10)

	gauinpfile="NICS"
	do ifile=1,nfile
		write(c200tmp,"(a,i4.4,a)") trim(gauinpfile),ifile,".gjf"
		open(10,file=c200tmp,status="replace")
		write(*,"(a,a,a)") " Outputting ",trim(c200tmp)," to current folder..."
		!Move keywords and coordinate from template file into NMR input file
		do i=1,iendcoord
			if (ifile>1.and.index(gauinpcontent(i),'#')/=0) then
				write(10,"(a)") trim(gauinpcontent(i))//" guess=read"
			else
				write(10,"(a)") trim(gauinpcontent(i))
			end if
		end do
		!Write Bq information
		itmp=0
		do i=1,nx
			do j=1,ny
				do k=1,nz
					itmp=itmp+1
                    call getgridxyz(i,j,k,rnowx,rnowy,rnowz)
					if (itmp<=(ifile-1)*numbqper) cycle
					if (itmp>ifile*numbqper) exit
					write(10,"('Bq ',3f12.6)") rnowx*b2a,rnowy*b2a,rnowz*b2a
				end do
			end do
		end do
		write(10,*)
		!Write connectivity explicitly
		if (ifile/=nfile) then
			do i=1,NICSnptlim
				write(10,"(i7)") i
			end do
		else if (ifile==nfile) then
			do i=1,npttot-(ifile-1)*numbqper+ncenter
				write(10,"(i7)") i
			end do
		end if
		!Write remaining part
		do i=iendcoord+1,numgauline
			write(10,"(a)") gauinpcontent(i)
		end do
		close(10)
	end do
end if
write(*,*) "Now please run these input files by Gaussian"
write(*,*)
!Load NICS from Gaussian output file
if (allocated(cubmat)) deallocate(cubmat)
allocate(cubmat(nx,ny,nz))
write(*,*) "Input the path of Gaussian output file of NMR task"
write(*,"(a)") " Assume that you input ""C:\ltwd\NICS"", then C:\ltwd\NICS0001.out, C:\ltwd\NICS0002.out, &
&C:\ltwd\NICS0003.out... will be loaded (.log suffix is also allowed)"
do while(.true.)
	read(*,"(a)") gauoutfile
	suffix=".out"
	inquire(file=trim(gauoutfile)//"0001"//suffix,exist=alive)
	if (alive) exit
	if (.not.alive) then
		suffix=".log"
		inquire(file=trim(gauoutfile)//"0001"//suffix,exist=alive)
	end if
	if (alive) exit
	write(*,"(a)") " Error: Unable to find either "//trim(gauoutfile)//"0001.out or "//trim(gauoutfile)//"0001.log"
	write(*,*) "Please input the path again"
end do
100 write(*,*) "Load which term?"
write(*,*) "1: Isotropic  2: Anisotropy  3: XX component  4: YY component  5: ZZ component"
read(*,*) iload
do ifile=1,nfile
	write(c200tmp,"(a,i4.4,a)") trim(gauoutfile),ifile,suffix
	inquire(file=c200tmp,exist=alive)
	if (.not.alive) then
		write(*,"(' Error: Unable to find ',a)") trim(c200tmp)
		write(*,*) "Press ENTER button to exit"
		read(*,*)
		return
	end if
	write(*,"(' Loading ',a,'...')") trim(c200tmp)
	open(10,file=c200tmp,status="old")
	call loclabel(10,"GIAO Magnetic shielding tensor",ifound)
    if (ifound==0) then
		write(*,*) "Error: Unable to find ""GIAO Magnetic shielding tensor"" field!"
        write(*,*) "Please check this file to make sure that the task has normally finished"
        write(*,*) "Press ENTER button to exit"
        read(*,*)
        return
    end if
	read(10,*)
	!Detect format. The NMR output format changes since G09 D.01 to leave more space for atomic index
	read(10,"(a80)") c200tmp
	backspace(10)
	iformat=1
	if (c200tmp(25:25)=='=') iformat=2 !Since G09 D.01
	
	do i=1,ncenter !Skip atom's result
		read(10,*)
		read(10,*)
		read(10,*)
		read(10,*)
		read(10,*)
	end do
	itmp=0
	iloadthis=0
	do i=1,nx
		do j=1,ny
			do k=1,nz
				itmp=itmp+1
				if (itmp<=(ifile-1)*numbqper) cycle
				if (itmp>ifile*numbqper) exit
				if (iload==1.or.iload==2) then
					iloadthis=iloadthis+1
                    if (iformat==1) then
					    if (iload==1) read(10,"(22x,f10.4)",iostat=ierror) cubmat(i,j,k)
					    if (iload==2) read(10,"(48x,f10.4)",iostat=ierror) cubmat(i,j,k)
					else if (iformat==2) then
					    if (iload==1) read(10,"(26x,f10.4)",iostat=ierror) cubmat(i,j,k)
					    if (iload==2) read(10,"(52x,f10.4)",iostat=ierror) cubmat(i,j,k)
					end if
					if (ierror/=0) then
						write(*,"(' Error: Unable to load the',i7,'th Bq in this file!')") iloadthis
						write(*,"(' This Bq should correspond to the',i7,'th center in this file')") ncenter+iloadthis
						write(*,*) "Please double check your grid setting and ""NICSnptlim"" in settings.ini"
                        write(*,*) "Press ENTER button to exit"
						read(*,*)
						return
					end if
					read(10,*)
					read(10,*)
					read(10,*)
					read(10,*)
				else
					read(10,*)
					if (iload==3) then
						read(10,"(8x,f10.4)") cubmat(i,j,k)
						read(10,*)
						read(10,*)
					else if (iload==4) then
						read(10,*)
						read(10,"(24x,f10.4)") cubmat(i,j,k)
						read(10,*)
					else if (iload==5) then
						read(10,*)
						read(10,*)
						read(10,"(42x,f10.4)") cubmat(i,j,k)
					end if
					read(10,*)
				end if
			end do
		end do
	end do
	close(10)
end do
write(*,*) "Loading finished!"
do while(.true.)
	write(*,*)
	write(*,*) "-1 Load another ICSS form"
	write(*,*) "0 Return to main menu"
	if (iload==1) write(*,*) "1 Visualize iso-chemical shielding surface"
	if (iload==2) write(*,*) "1 Visualize aniso-chemical shielding surface"
	if (iload==3) write(*,*) "1 Visualize XX-chemical shielding surface"
	if (iload==4) write(*,*) "1 Visualize YY-chemical shielding surface"
	if (iload==5) write(*,*) "1 Visualize ZZ-chemical shielding surface"
	if (iload==1) write(*,*) "2 Export the grid data to ICSS.cub current folder"
	if (iload==2) write(*,*) "2 Export the grid data to AICSS.cub current folder"
	if (iload==3) write(*,*) "2 Export the grid data to ICSSXX.cub current folder"
	if (iload==4) write(*,*) "2 Export the grid data to ICSSYY.cub current folder"
	if (iload==5) write(*,*) "2 Export the grid data to ICSSZZ.cub current folder"
	read(*,*) isel
	if (isel==-1) then
		goto 100
	else if (isel==0) then
		exit
	else if (isel==1) then
		call drawisosurgui(1)
	else if (isel==2) then
		if (iload==1) open(10,file="ICSS.cub",status="replace")
		if (iload==2) open(10,file="AICSS.cub",status="replace")
		if (iload==3) open(10,file="ICSSXX.cub",status="replace")
		if (iload==4) open(10,file="ICSSYY.cub",status="replace")
		if (iload==5) open(10,file="ICSSZZ.cub",status="replace")
		call outcube(cubmat,nx,ny,nz,orgx,orgy,orgz,gridv1,gridv2,gridv3,10)
		close(10)
		write(*,"(a)") " The cube file has been exported to current folder"
	end if
end do
end subroutine




!---------------------------------------------
!------- HOMA / Bird aromaticity index -------
!---------------------------------------------
subroutine HOMA_Bird
use defvar
use util
implicit real*8 (a-h,o-z)
integer :: numHOMAatm=6,HOMAatm(1000),numBirdatm=5,Birdatm(1000)
real*8 :: HOMArefbond(nelesupp,nelesupp)=-1D0,HOMAsigma(nelesupp,nelesupp)=0D0
real*8 :: Birda(nelesupp,nelesupp)=-1D0,Birdb(nelesupp,nelesupp)=-1D0
real*8 :: BirdVref(100)=-1
real*8,allocatable :: BirdN(:)
character C200tmp*200,c2000tmp*2000

if (all(HOMArefbond==-1D0)) then !If =-1, means missing reference value
	HOMArefbond(5,6)=1.4235D0
	HOMArefbond(6,5)=HOMArefbond(5,6)
	HOMArefbond(5,7)=1.402D0
	HOMArefbond(7,5)=HOMArefbond(5,7)
	HOMArefbond(6,6)=1.388D0
	HOMArefbond(6,7)=1.334D0
	HOMArefbond(7,6)=HOMArefbond(6,7)
	HOMArefbond(6,8)=1.265D0
	HOMArefbond(8,6)=HOMArefbond(6,8)
	HOMArefbond(6,15)=1.698D0
	HOMArefbond(15,6)=HOMArefbond(6,15)
	HOMArefbond(6,16)=1.677D0
	HOMArefbond(16,6)=HOMArefbond(6,16)
	HOMArefbond(7,7)=1.309D0
	HOMArefbond(7,8)=1.248D0
	HOMArefbond(8,7)=HOMArefbond(7,8)
	HOMAsigma(5,6)=104.507D0
	HOMAsigma(6,5)=HOMAsigma(5,6)
	HOMAsigma(5,7)=72.03D0
	HOMAsigma(7,5)=HOMAsigma(5,7)
	HOMAsigma(6,6)=257.7D0
	HOMAsigma(6,7)=93.52D0
	HOMAsigma(7,6)=HOMAsigma(6,7)
	HOMAsigma(6,8)=157.38D0
	HOMAsigma(8,6)=HOMAsigma(6,8)
	HOMAsigma(6,15)=118.91D0
	HOMAsigma(15,6)=HOMAsigma(6,15)
	HOMAsigma(6,16)=94.09D0
	HOMAsigma(16,6)=HOMAsigma(6,16)
	HOMAsigma(7,7)=130.33D0
	HOMAsigma(7,8)=57.21D0
	HOMAsigma(8,7)=HOMAsigma(7,8)
end if
if (all(Birda==-1D0)) then !If =-1, means missing reference value
	Birda(5,7)=7.72D0
	Birda(7,5)=Birda(5,7)
	Birdb(5,7)=2.16D0
	Birdb(7,5)=Birdb(5,7)
	Birda(6,6)=6.80D0
	Birdb(6,6)=1.71D0
	Birda(6,7)=6.48D0
	Birda(7,6)=Birda(6,7)
	Birdb(6,7)=2.00D0
	Birdb(7,6)=Birdb(6,7)
	Birda(6,8)=5.75D0
	Birda(8,6)=Birda(6,8)
	Birdb(6,8)=1.85D0
	Birdb(8,6)=Birdb(6,8)
	Birda(6,16)=11.9D0
	Birda(16,6)=Birda(6,16)
	Birdb(6,16)=2.59D0
	Birdb(16,6)=Birdb(6,16)
	Birda(7,8)=4.98D0
	Birda(8,7)=Birda(7,8)
	Birdb(7,8)=1.41D0
	Birdb(8,7)=Birdb(7,8)
	Birda(7,7)=5.28D0
	Birdb(7,7)=1.41D0
end if
if (all(BirdVref==-1D0)) then
	BirdVref(5)=35D0
	BirdVref(6)=33.2D0	
end if

do while(.true.)
	write(*,*)
	call menutitle("HOMA / Bird aromaticity index",10,1)
	write(*,*) "-1 Return"
	write(*,*) "0 Start calculation for HOMA!"
	write(*,*) "1 Adjust parameters for HOMA calculation"
	write(*,*) "2 Start calculation for Bird aromaticity index!"
	write(*,*) "3 Adjust a and b parameters for Bird aromaticity index calculation"
	write(*,*) "4 Adjust reference V parameter for Bird aromaticity index calculation"
	read(*,*) isel
	if (isel==-1) then
		exit
	else if (isel==0) then
		write(*,"(a)") " Current reference bond length (Angstrom) and sigma (Angstrom^-2) parameters:"
		do iref=1,nelesupp
			do jref=iref,nelesupp
				if (HOMArefbond(iref,jref)/=-1) write(*,"(' ',a,a,a,a,2f12.4)") ind2name(iref),'-',ind2name(jref),':',HOMArefbond(iref,jref),HOMAsigma(iref,jref)
			end do
		end do
		write(*,*)
		do while(.true.)
			write(*,"(a)") " Input indices of the atoms according to bonding relationship in the ring, e.g. 1,5,6,7,8,12"
			write(*,*) "(Input q can return)"
			read(*,"(a)") c2000tmp
			if (c2000tmp=='q') exit
			call str2arr(c2000tmp,numHOMAatm,HOMAatm)
			HOMAval=1D0
            write(*,*)
			write(*,*) "        Atom pair         Contribution  Bond length(Angstrom)"
			do iidx=1,numHOMAatm
				jidx=iidx+1
				if (iidx==numHOMAatm) jidx=1
				iatm=HOMAatm(iidx) !Actual atom index in present system
				jatm=HOMAatm(jidx)
				iatmeleidx=a(iatm)%index !Index in periodic table
				jatmeleidx=a(jatm)%index
				refbondlen=HOMArefbond(iatmeleidx,jatmeleidx)
				refsigma=HOMAsigma(iatmeleidx,jatmeleidx)
				if (refbondlen==-1D0) then
					write(*,"(' Error: Missing reference parameter for ',a,'-',a)") ind2name(iatmeleidx),ind2name(jatmeleidx)
					exit
				end if
				paircontri=-refsigma/numHOMAatm*(refbondlen-atomdist(iatm,jatm,1)*b2a)**2
				write(*,"(i5,'(',a,')  --',i5,'(',a,'):',f15.6,f16.6)") iatm,ind2name(iatmeleidx),jatm,ind2name(jatmeleidx),paircontri,atomdist(iatm,jatm,1)*b2a
				HOMAval=HOMAval+paircontri
				if (iidx==numHOMAatm) write(*,"(a,f12.6)") " HOMA value is",HOMAval
			end do
			write(*,*)
		end do
	else if (isel==1) then
		write(*,"(a)") " Current reference bond length (Angstrom) and sigma (Angstrom^-2) parameters:"
		do iref=1,nelesupp
			do jref=iref,nelesupp
				if (HOMArefbond(iref,jref)/=-1) write(*,"(' ',a,a,a,a,2f12.5)") ind2name(iref),'- ',ind2name(jref),':',HOMArefbond(iref,jref),HOMAsigma(iref,jref)
			end do
		end do
		do while(.true.)
			write(*,*) "Input two element indices and new bond length and sigma parameter"
			write(*,"(a)") " e.g. 6,7,1.334,93.52 means set reference bond length and sigma for C-N to 1.334 Angstrom and 93.52 respectively"
			write(*,*) "(Input q can return)"
			read(*,"(a)") C200tmp
			if (C200tmp(1:1)=='q') exit
			read(C200tmp,*) itmp,jtmp,refbondtmp,sigmatmp
			HOMArefbond(itmp,jtmp)=refbondtmp
			HOMArefbond(jtmp,itmp)=refbondtmp
			HOMAsigma(itmp,jtmp)=sigmatmp
			HOMAsigma(jtmp,itmp)=sigmatmp
			write(*,*) "Done!"
		end do
	
	else if (isel==2) then
	    write(*,*) "Note: Default a and b parameters are taken from Tetrahedron, 57, 5715 (2001)"
		write(*,*) "Current a and b parameters:"
		do iref=1,nelesupp
			do jref=iref,nelesupp
				if (Birda(iref,jref)/=-1) write(*,"(' ',a,a,a,a,2f12.5)") ind2name(iref),'- ',ind2name(jref),':',Birda(iref,jref),Birdb(iref,jref)
			end do
		end do
		write(*,*)
		write(*,*) "Current reference V parameters:"	
		do itmp=1,size(BirdVref)
			if (BirdVref(itmp)==-1) cycle
			write(*,"(i4,' centers, value:',f10.4)") itmp,BirdVref(itmp)
		end do
		write(*,*)
		do while(.true.)
			write(*,"(a)") " Input indices of the atoms according to bonding relationship in the ring, e.g. 1,5,6,7,8,12"
			write(*,*) "(Input q can return)"
			read(*,"(a)") c2000tmp
			if (c2000tmp=='q') exit
			call str2arr(c2000tmp,numBirdatm,Birdatm)
			if (BirdVref(numBirdatm)==-1) then
				write(*,*) "Error: Missing reference V parameter for this number of centers!"
				exit
			end if
			allocate(BirdN(numBirdatm))
			write(*,*) "        Atom pair             N term   Bond length(Angstrom)"
			do iidx=1,numBirdatm
				jidx=iidx+1
				if (iidx==numBirdatm) jidx=1
				iatm=Birdatm(iidx) !Actual atom index in present system
				jatm=Birdatm(jidx)
				iatmeleidx=a(iatm)%index !Element index in periodic table
				jatmeleidx=a(jatm)%index
				Birdanow=Birda(iatmeleidx,jatmeleidx)
				Birdbnow=Birdb(iatmeleidx,jatmeleidx)
				if (Birdanow==-1D0) then
					write(*,"(' Error: Missing a and b parameters for ',a,'-',a)") ind2name(iatmeleidx),ind2name(jatmeleidx)
					exit
				end if
				BirdN(iidx)=Birdanow/(atomdist(iatm,jatm,1)*b2a)**2-Birdbnow
				write(*,"(i5,'(',a,')  --',i5,'(',a,'):',f15.6,f16.6)") iatm,ind2name(iatmeleidx),jatm,ind2name(jatmeleidx),BirdN(iidx),atomdist(iatm,jatm,1)*b2a
				if (iidx==numBirdatm) then
					avgBirdN=sum(BirdN)/numBirdatm
					BirdVnow=dsqrt(sum((BirdN(:)-avgBirdN)**2)/numBirdatm)*100/avgBirdN
					Birdval=100*(1-BirdVnow/BirdVref(numBirdatm))
					write(*,"(a,f12.6)") " Bird aromaticity index is",Birdval
				end if
			end do
			deallocate(BirdN)
			write(*,*)
		end do
	else if (isel==3) then
		write(*,*) "Current a and b parameters:"
		do iref=1,nelesupp
			do jref=iref,nelesupp
				if (Birda(iref,jref)/=-1) write(*,"(' ',a,a,a,a,2f12.5)") ind2name(iref),'- ',ind2name(jref),':',Birda(iref,jref),Birdb(iref,jref)
			end do
		end do
		do while(.true.)
			write(*,*) "Input two element indices and a and b parameters"
			write(*,"(a)") " e.g. 6,7,6.941,2.205 means set a and b parameters for C-N to 6.941 and 2.205 respectively"
			write(*,*) "(Input q can return)"
			read(*,"(a)") C200tmp
			if (C200tmp(1:1)=='q') exit
			read(C200tmp,*) itmp,jtmp,Birdatmp,Birdbtmp
			Birda(itmp,jtmp)=Birdatmp
			Birda(jtmp,itmp)=Birda(itmp,jtmp)
			Birdb(itmp,jtmp)=Birdbtmp
			Birdb(jtmp,itmp)=Birdb(itmp,jtmp)
			write(*,*) "Done!"
		end do
	else if (isel==4) then
		write(*,*) "Current reference V parameters:"	
		do itmp=1,size(BirdVref)
			if (BirdVref(itmp)==-1) cycle
			write(*,"(i4,' centers, value:',f10.4)") itmp,BirdVref(itmp)
		end do
		write(*,*) "Set the parameter for how many centers? e.g. 5"
		read(*,*) nBirdcentmp
		write(*,*) "Set to which value? e.g. 33.4"
		read(*,*) BirdVref(nBirdcentmp)
		write(*,*) "Done!"
	end if
end do
end subroutine




!------------------------------------------------------------------------
!------- Reparameterized HOMA (HOMAc and HOMER) aromaticity index -------
!------------------------------------------------------------------------
!itype=1: HOMAc   =2: HOMER
subroutine HOMA_reparm(itype)
use defvar
use util
implicit real*8 (a-h,o-z)
integer :: numHOMAatm=6,HOMAatm(1000)
real*8 :: refbond(nelesupp,nelesupp)=-1D0,sigma(nelesupp,nelesupp)=0D0,HOMAval
character C200tmp*200,label*5

!Table 1 of HOMAc original paper
if (itype==1) then !HOMAc
	refbond(6,6)=1.392D0
	refbond(6,7)=1.333D0
	refbond(7,6)=refbond(6,7)
	refbond(6,8)=1.315D0
	refbond(8,6)=refbond(6,8)
	refbond(7,7)=1.318D0
	sigma(6,6)=153.37D0
	sigma(6,7)=111.83D0
	sigma(7,6)=sigma(6,7)
	sigma(6,8)=335.16D0
	sigma(8,6)=sigma(6,8)
	sigma(7,7)=98.99D0
    label="HOMAc"
	call menutitle("HOMAc (HOMA based on computational bonds)",10,1)
else if (itype==2) then !HOMER
	refbond(6,6)=1.437D0
	refbond(6,7)=1.390D0
	refbond(7,6)=refbond(6,7)
	refbond(6,8)=1.379D0
	refbond(8,6)=refbond(6,8)
	refbond(7,7)=1.375D0
	sigma(6,6)=950.74D0
	sigma(6,7)=506.43D0
	sigma(7,6)=sigma(6,7)
	sigma(6,8)=164.96D0
	sigma(8,6)=sigma(6,8)
	sigma(7,7)=187.36D0
    label="HOMER"
	call menutitle("HOMER (Harmonic Oscillator Model of Excited-state aRomaticity)",10,1)
end if

write(*,"(a)") " Reference bond length (Angstrom) and sigma parameters (Angstrom^-2) defined by "//label//":"
do iref=1,nelesupp
	do jref=iref,nelesupp
		if (refbond(iref,jref)/=-1) write(*,"(' ',a,a,a,a,2f12.4)") ind2name(iref),'-',ind2name(jref),':',refbond(iref,jref),sigma(iref,jref)
	end do
end do
do while(.true.)
	write(*,*)
	write(*,"(a)") " Input indices of the atoms according to bonding relationship in the ring, e.g. 1,5,6,7,8,12"
	write(*,*) "(Input q can exit)"
	read(*,"(a)") C200tmp
	if (C200tmp=='q') exit
	call str2arr(C200tmp,numHOMAatm,HOMAatm)
	HOMAval=1D0
    write(*,*)
	write(*,*) "        Atom pair         Contribution  Bond length(Angstrom)"
	do iidx=1,numHOMAatm
		jidx=iidx+1
		if (iidx==numHOMAatm) jidx=1
		iatm=HOMAatm(iidx) !Actual atom index in present system
		jatm=HOMAatm(jidx)
		iatmeleidx=a(iatm)%index !Element index in periodic table
		jatmeleidx=a(jatm)%index
		refbondlen=refbond(iatmeleidx,jatmeleidx)
		refsigma=sigma(iatmeleidx,jatmeleidx)
		if (refbondlen==-1D0) then
			write(*,"(' Error: Missing reference parameter for ',a,'-',a)") ind2name(iatmeleidx),ind2name(jatmeleidx)
			exit
		end if
		paircontri=-refsigma/numHOMAatm*(refbondlen-atomdist(iatm,jatm,1)*b2a)**2
		write(*,"(i5,'(',a,')  --',i5,'(',a,'):',f15.6,f16.6)") iatm,ind2name(iatmeleidx),jatm,ind2name(jatmeleidx),paircontri,atomdist(iatm,jatm,1)*b2a
		HOMAval=HOMAval+paircontri
		if (iidx==numHOMAatm) write(*,"(1x,a,f12.6)") label//" value is",HOMAval
	end do
end do
end subroutine



!!-----------------------------------------
!!------------ AV1245 index ---------------
!!-----------------------------------------
subroutine AV1245
use defvar
use util
use NAOmod
implicit real*8 (a-h,o-z)
character c2000tmp*2000
integer,allocatable :: atmarr(:),atmarrorg(:)
integer cenind(2000),minidx(4)
real*8,allocatable :: PSmat(:,:),PSmatA(:,:),PSmatB(:,:)

iopsh=0
call ask_Sbas_PBC

if (allocated(CObasa)) then !Calculate AV1245 in original basis
    write(*,*) "Calculating PS matrix, please wait..."
    if (allocated(Palpha)) then !Open shell
        iopsh=1
        allocate(PSmatA(nbasis,nbasis),PSmatB(nbasis,nbasis))
        PSmatA=matmul_blas(Palpha,Sbas,nbasis,nbasis,0,0)
        PSmatB=matmul_blas(Pbeta,Sbas,nbasis,nbasis,0,0)
    else
        allocate(PSmat(nbasis,nbasis))
        PSmat=matmul_blas(Ptot,Sbas,nbasis,nbasis,0,0)
    end if
    ifNAO=0
else !Load NAO and DMNAO information
    write(*,"(a)") " Basis information is not presented, therefore trying to load natural atomic orbital (NAO) information from input file"
    open(10,file=filename,status="old")
    call checkNPA(ifound);if (ifound==0) return
    call loadNAOinfo
    write(*,*) "Loading NAO information finished!"
    call checkDMNAO(ifound);if (ifound==0) return
    call loadDMNAO
    close(10)
    write(*,*) "Loading density matrix in NAO basis finished!"
    write(*,*) "The AV1245 will be calculated based on NAOs"
    if (iopshNAO==0) then
        allocate(PSmat(numNAO,numNAO))
        PSmat=DMNAO
    else if (iopshNAO==1) then !Open shell
        iopsh=1
        allocate(PSmatA(numNAO,numNAO),PSmatB(numNAO,numNAO))
        PSmatA=DMNAOa
        PSmatB=DMNAOb
    end if
    nbasis=numNAO
    ifNAO=1
    !Move information from NAO variables to common variables, so that multi-center bond order routines could be used
    if (allocated(basstart)) deallocate(basstart,basend)
    allocate(basstart(ncenter),basend(ncenter))
    basstart=NAOinit
    basend=NAOend
end if
iMCBOtype_old=iMCBOtype
iMCBOtype=2

do while(.true.)
    write(*,*)
    write(*,*) "                      --------- AV1245 and AVmin ---------"
    write(*,*) "Input index of the atoms in the order of connectivity, e.g. 2,3,7,18,19,20"
    write(*,*) "To exit, input ""q"""
    !When NAO information is loaded form NBO output file, geometry information is not available and cannot generate connectivity
    if (ifNAO==0) write(*,"(a)") " Hint: If input ""d"" and press ENTER button, then you can input the indices in arbitrary order because the actual order &
    &will be automatically guessed, however in this case any atom should not connect to more than two atoms in the ring"
    read(*,"(a)") c2000tmp
    
    if (index(c2000tmp,'q')/=0) then
        exit
    else if (index(c2000tmp,'d')/=0) then
        if (.not.allocated(connmat)) call genconnmat(1,1) !Generate connectivity matrix
        write(*,*)
        write(*,*) "Input index of the atoms, the order is arbitrary"
        write(*,*) "For example: 1,3-4,6-8,10-14"
        read(*,"(a)") c2000tmp
        call str2arr(c2000tmp,natm)
        allocate(atmarr(natm),atmarrorg(natm))
        call str2arr(c2000tmp,natm,atmarrorg)
        !Reorganize the atmarrorg to correct sequence as atmarr according to connectivity
        atmarr=0
        atmarr(1)=atmarrorg(1)
        inow=atmarr(1) !Current atom
        atmarrorg(1)=0 !This atom has been picked out, so set to zero
        do idx=2,natm
            do jdx=1,natm
                if (atmarrorg(jdx)==0) cycle
                jatm=atmarrorg(jdx)
                if (connmat(inow,jatm)/=0) then
                    inow=jatm
                    atmarr(idx)=inow
                    atmarrorg(jdx)=0
                    exit
                end if
            end do
            if (jdx==natm+1) then
                write(*,"(' Failed to determine connectivity of atom',i6)") inow
                exit
            end if
        end do
        deallocate(atmarrorg)
        if (any(atmarr<=0)) then
            write(*,"(a)") " Unfortunately, the order was not successfully recognized, you should manually input &
            &the atom indices according to connectivity"
            write(*,*) "Press ENTER button to continue"
            read(*,*)
            deallocate(atmarr)
            cycle
        else
            write(*,*) "The order of the atoms in the ring has been successfully identified"
            write(*,*)
        end if
    else
        call str2arr(c2000tmp,natm)
        allocate(atmarr(natm))
        call str2arr(c2000tmp,natm,atmarr)
    end if
    
    write(*,"(' Number of selected atoms:',i6)") natm
    write(*,*) "Atomic sequence:"
    write(*,"(12i6)") atmarr
    write(*,*)
    totval=0
    ipos=1
    AVmin=1D10
    do while(.true.)
        cenind(1)=atmarr(ipos)
        if (ipos+1>natm) then
            cenind(2)=atmarr(ipos+1-natm)
        else
            cenind(2)=atmarr(ipos+1)
        end if
        if (ipos+3>natm) then
            cenind(3)=atmarr(ipos+3-natm)
        else
            cenind(3)=atmarr(ipos+3)
        end if
        if (ipos+4>natm) then
            cenind(4)=atmarr(ipos+4-natm)
        else
            cenind(4)=atmarr(ipos+4)
        end if
        if (iopsh==0) then
            call calcmultibndord(4,cenind,PSmat,nbasis,tmpval)
        else
            call calcmultibndord(4,cenind,PSmatA,nbasis,tmpvalA)
            call calcmultibndord(4,cenind,PSmatB,nbasis,tmpvalB)
            tmpval=8*(tmpvalA+tmpvalB) !8=2^(n-1)
        end if
        tmpval=tmpval/3 !Convert 4c-MCI to 4c-ESI according to Eq.10 of AV1245 paper
        write(*,"(' 4-center electron sharing index of',4i6,':',f14.8)") cenind(1:4),tmpval
        if (abs(tmpval)<AVmin) then
            AVmin=abs(tmpval)
            minidx(:)=cenind(1:4)
        end if
        totval=totval+tmpval
        if (ipos==natm) exit
        ipos=ipos+1
    end do
    
    totval=totval/natm
    write(*,"(/,a,f14.8)") " AV1245 times 1000 for the selected atoms is",totval*1000
    write(*,"(a,f12.6,' (',4i5,')')") " AVmin times 1000 for the selected atoms is ",AVmin*1000,minidx(:)
    !write(*,"(a,f14.8)") " AV1245 times 1000 for the selected atoms is",totval*1000*0.635 !mimic data of AV1245 paper
    deallocate(atmarr)
end do

iMCBOtype=iMCBOtype_old
end subroutine




!---------------------------------------
!----------- Multi-center index --------
!---------------------------------------
!ientry denotes how this module is entered. =2 Normal MCBO =-3 MCBO under Lowdin symmetrized basis
subroutine multicenter(ientry)
use defvar
use util
implicit real*8 (a-h,o-z)
real*8,allocatable :: PSmat(:,:),PSmata(:,:),PSmatb(:,:),PSmattot(:,:)
real*8 maxbndord
integer ientry
integer cenind(2000) !Can maximally deal with 2000 centers
integer maxcenind(2000) !Used to store the combination that has the maximum bond order during automatic search
character c2000tmp*2000

allocate(PSmat(nbasis,nbasis),PSmattot(nbasis,nbasis))
ntime=1 !Closed-shell
if (ientry==2) then
    write(*,*) "Calculating PS matrix, please wait..."
    PSmattot=matmul_blas(Ptot,Sbas,nbasis,nbasis,0,0)
else
    PSmattot=Ptot
end if
if (wfntype==1.or.wfntype==2.or.wfntype==4) then !Open-shell
    allocate(PSmata(nbasis,nbasis),PSmatb(nbasis,nbasis))
	ntime=3
    if (ientry==2) then
        PSmata=matmul_blas(Palpha,Sbas,nbasis,nbasis,0,0)
        PSmatb=matmul_blas(Pbeta,Sbas,nbasis,nbasis,0,0)
    else
        PSmata=Palpha
        PSmatb=Pbeta
    end if
end if

if (iMCBOtype==0) then
    if (ientry==2) write(*,"(a)") " Note: Because the PS matrix may be not symmetric, the result may be dependent of &
    &inputting order of atomic indices. Settings the iMCBOtype in settings.ini to 1 is recommended, in this case the results corresponding &
    &to forward and reverse inputting orders will be automatically averaged"
else if (iMCBOtype==1) then
    write(*,"(a)") " Note: Since iMCBOtype in settings.ini has been set to 1, the multi-center bond order will be &
    &reported after averaging the results corresponding to forward and reverse inputting directions"
else if (iMCBOtype==2) then
    write(*,"(a)") " Note: Since iMCBOtype in settings.ini has been set to 2, the multi-center bond order will be &
    &reported by taking all possible permutations into account"
end if

do while(.true.)
	write(*,*)
	write(*,*) "Input atom indices, e.g. 3,4,7,8,10   (number of centers is arbitrary)"
    write(*,"(a)") " Note: The input order must be in consistency with atomic connectivity. You can also input e.g. 4-10 if the indices are contiguous"
	write(*,*) "Input -3/-4/-5/-6 will search all possible three/four/five/six-center bonds"
	write(*,*) "Input 0 can return to upper-level menu"
	read(*,"(a)") c2000tmp

	if (c2000tmp(1:1)=='0') then
		Return
	else if (c2000tmp(1:1)/='-') then
		call str2arr(c2000tmp,nbndcen,cenind)
		
		do itime=1,ntime
			if (wfntype==0.or.wfntype==3) then
				PSmat=PSmattot
			else if (wfntype==1.or.wfntype==2.or.wfntype==4) then
				if (itime==1) PSmat=PSmattot
				if (itime==2) PSmat=PSmata
				if (itime==3) PSmat=PSmatb
			end if
			call calcmultibndord(nbndcen,cenind,PSmat,nbasis,accum) !accum is pristine result without any factor
			if (itime==1) bndordmix=accum
			if (itime==2) bndordalpha=accum*2**(nbndcen-1)
			if (itime==3) bndordbeta=accum*2**(nbndcen-1)
		end do
		if (wfntype==0.or.wfntype==3) then
            if (accum>1D-8) then
			    write(*,"(a,f16.10)") " The multicenter bond order:",accum
            else
			    write(*,"(a,1PE20.10)") " The multicenter bond order:",accum
            end if
			!Normalized multicenter bond order, see Electronic Aromaticity Index for Large Rings DOI: 10.1039/C6CP00636A
			!When it is negative, first obtain **(1/n) using its absolute value, then multiply it by -1
			write(*,"(a,f16.10)") " The normalized multicenter bond order:",accum/abs(accum) * (abs(accum)**(1D0/nbndcen))
			
		else if (wfntype==1.or.wfntype==2.or.wfntype==4) then
			totbndorder=bndordalpha+bndordbeta
            if (totbndorder>1D-5) then
			    write(*,"(a,f13.7)") " The multicenter bond order from alpha density matrix:",bndordalpha
			    write(*,"(a,f13.7)") " The multicenter bond order from beta density matrix: ",bndordbeta
			    write(*,"(a,f13.7)") " The sum of multicenter bond order from alpha and beta parts:    ",totbndorder
            else
			    write(*,"(a,1PE20.10)") " The multicenter bond order from alpha density matrix:",bndordalpha
			    write(*,"(a,1PE20.10)") " The multicenter bond order from beta density matrix: ",bndordbeta
			    write(*,"(a,1PE17.10)") " The sum of multicenter bond order from alpha and beta parts:    ",totbndorder
            end if
			write(*,"(a,f13.7)") " Above result in normalized form:",totbndorder/abs(totbndorder) * (abs(totbndorder)**(1D0/nbndcen))
            if (bndordmix>1D-5) then
			    write(*,"(a,f13.7)") " The multicenter bond order from mixed alpha&beta density matrix:",bndordmix
            else
			    write(*,"(a,1PE16.7)") " The multicenter bond order from mixed alpha&beta density matrix:",bndordmix
            end if
			write(*,"(a,f13.7)") " Above result in normalized form:",bndordmix/abs(bndordmix) * (abs(bndordmix)**(1D0/nbndcen))
		end if
		
	else if (c2000tmp(1:1)=='-') then !Automatic search
		read(c2000tmp,*) nbndcen
		nbndcen=abs(nbndcen)
		PSmat=PSmattot
		!Search all combinations. Owing to simplicity and efficiency consideration, for open-shell system, compulsory to use mixed alpha&beta density matrix
		if (wfntype==1.or.wfntype==2.or.wfntype==4) write(*,"(a)") "Note: The bond order considered here comes from mixed alpha&beta density matrix"
		write(*,*)
		write(*,*) "Input magnitude threshold for printing bond orders, e.g. 0.03"
		read(*,*) thres
		
		nfound=0
		maxbndord=0D0
		if (nbndcen/=3) write(*,*) "Note: The search may be not exhaustive. Please wait..."
		if (nbndcen==3) then
			!All combinations
			do iatm=1,ncenter
				do jatm=iatm+1,ncenter
					do katm=jatm+1,ncenter
						cenind(1)=iatm
						cenind(2)=jatm
						cenind(3)=katm
						!Clockwise and anticlockwise
						do iseq=1,2
							if (iseq==2) call invarr(cenind(1:nbndcen))
							call calcmultibndord(nbndcen,cenind,PSmat,nbasis,accum)
							if (abs(accum)>=thres) then
								tmp=accum/abs(accum) * (abs(accum)**(1D0/nbndcen))
								write(*,"(3i6,'  Result:',f10.6,'  Normalized:',f10.5)") cenind(1:nbndcen),accum,tmp
								nfound=nfound+1
							end if
							if (abs(accum)>maxbndord) then
								maxbndord=accum
								maxcenind=cenind
							end if
						end do
					end do
				end do
			end do
		else if (nbndcen==4) then
			!$OMP PARALLEL DO private(iatm,jatm,katm,latm,cenind,iseq,accum,tmp) shared(nfound) schedule(dynamic) NUM_THREADS(nthreads)
			do iatm=1,ncenter
				do jatm=iatm+1,ncenter
					do katm=jatm+1,ncenter
						do latm=katm+1,ncenter
							cenind(1)=iatm
							cenind(2)=jatm
							cenind(3)=katm
							cenind(4)=latm
							do iseq=1,2
								if (iseq==2) call invarr(cenind(1:nbndcen))
								call calcmultibndord(nbndcen,cenind,PSmat,nbasis,accum)
								if (abs(accum)>=thres) then
									tmp=accum/abs(accum) * (abs(accum)**(1D0/nbndcen))
									write(*,"(4i6,'  Result:',f10.6,'  Normalized:',f10.5)") cenind(1:nbndcen),accum,tmp
									nfound=nfound+1
								end if
								if (abs(accum)>maxbndord) then
									maxbndord=accum
									maxcenind=cenind
								end if
							end do
						end do
					end do
				end do
			end do
			!$OMP end parallel do
		else if (nbndcen==5) then
		 	do iatm=1,ncenter
				!$OMP PARALLEL DO private(jatm,katm,latm,matm,cenind,iseq,accum,tmp) shared(nfound) schedule(dynamic) NUM_THREADS(nthreads)
				do jatm=iatm+1,ncenter
					do katm=jatm+1,ncenter
						do latm=katm+1,ncenter
							do matm=latm+1,ncenter
								cenind(1)=iatm
								cenind(2)=jatm
								cenind(3)=katm
								cenind(4)=latm
								cenind(5)=matm
								do iseq=1,2
									if (iseq==2) call invarr(cenind(1:nbndcen))
									call calcmultibndord(nbndcen,cenind,PSmat,nbasis,accum)
									if (abs(accum)>=thres) then
										tmp=accum/abs(accum) * (abs(accum)**(1D0/nbndcen))
										write(*,"(5i6,'  Result:',f10.6,'  Normalized:',f10.5)") cenind(1:nbndcen),accum,tmp
										nfound=nfound+1
									end if
									if (abs(accum)>maxbndord) then
										maxbndord=accum
										maxcenind=cenind
									end if
								end do
							end do
						end do
					end do
				end do
				!$OMP end parallel do
			end do
		else if (nbndcen==6) then
			do iatm=1,ncenter
				!$OMP PARALLEL DO private(jatm,katm,latm,matm,cenind,iseq,accum,tmp) shared(nfound) schedule(dynamic) NUM_THREADS(nthreads)
				do jatm=iatm+1,ncenter
					do katm=jatm+1,ncenter
						do latm=katm+1,ncenter
							do matm=latm+1,ncenter
								do natm=matm+1,ncenter
									cenind(1)=iatm
									cenind(2)=jatm
									cenind(3)=katm
									cenind(4)=latm
									cenind(5)=matm
									cenind(6)=natm
									do iseq=1,2
										if (iseq==2) call invarr(cenind(1:nbndcen))
										call calcmultibndord(nbndcen,cenind,PSmat,nbasis,accum)
										if (abs(accum)>=thres) then
											tmp=accum/abs(accum) * (abs(accum)**(1D0/nbndcen))
											write(*,"(6i6,'  Result:',f10.6,'  Normalized:',f10.5)") cenind(1:nbndcen),accum,tmp
											nfound=nfound+1
										end if
										if (abs(accum)>maxbndord) then
											maxbndord=accum
											maxcenind=cenind
										end if
									end do
								end do
							end do
						end do
					end do
				end do
				!$OMP end parallel do
			end do
		end if
		if (nfound==0) then
			write(*,*) "No multi-center bonds above criteria were found"
			cycle
		end if
		write(*,*)
		write(*,*) "The maximum bond order is"
		tmp=maxbndord/abs(maxbndord) * (abs(maxbndord)**(1D0/nbndcen))
		if (nbndcen==3) write(*,"(3i6,'  Result:',f10.6,'  Normalized:',f10.5)") maxcenind(1:nbndcen),maxbndord,tmp
		if (nbndcen==4) write(*,"(4i6,'  Result:',f10.6,'  Normalized:',f10.5)") maxcenind(1:nbndcen),maxbndord,tmp
		if (nbndcen==5) write(*,"(5i6,'  Result:',f10.6,'  Normalized:',f10.5)") maxcenind(1:nbndcen),maxbndord,tmp
		if (nbndcen==6) write(*,"(6i6,'  Result:',f10.6,'  Normalized:',f10.5)") maxcenind(1:nbndcen),maxbndord,tmp
	end if
end do
end subroutine




!-------------------------------------------------
!-------- Multi-center index in NAO basis --------
!-------------------------------------------------
subroutine multicenterNAO
use defvar
use util
use NAOmod
implicit real*8 (a-h,o-z)
integer cenind(2000) !Can maximally deal with 2000 centers
character :: c2000tmp*2000

!Load NAO and DMNAO information
open(10,file=filename,status="old")
call checkNPA(ifound);if (ifound==0) return
call loadNAOinfo
call checkDMNAO(ifound);if (ifound==0) return
call loadDMNAO
close(10)

!Move information from NAO variables to common variables, so that multi-center bond order routines could be used
ncenter=ncenter_NAO
if (allocated(basstart)) deallocate(basstart,basend)
allocate(basstart(ncenter),basend(ncenter))
basstart=NAOinit
basend=NAOend

if (iMCBOtype==2) then
    write(*,"(a)") " Note: Since iMCBOtype in settings.ini has been set to 2, the multi-center bond order will be &
    &reported by taking all possible permutations into account"
end if

do while(.true.)
	write(*,*)
	write(*,*) "Input atom indices, e.g. 3,4,7,8,10   (number of centers is arbitrary)"
    write(*,"(a)") " Note: The input order must be in consistency with atomic connectivity. You can also input e.g. 4-10 if the indices are contiguous"
	write(*,*) "Input 0 can exit"
	read(*,"(a)") c2000tmp
	if (c2000tmp(1:1)=='0') then
		deallocate(basstart,basend)
		return
	else
		call str2arr(c2000tmp,nbndcen,cenind)

		if (.not.allocated(DMNAOb)) then !Closed shell
			call calcmultibndord(nbndcen,cenind,DMNAO,numNAO,bndord)
			if (nbndcen==2) then
				write(*,"(a,f16.10)") " The Wiberg bond order:",bndord
			else
				write(*,"(a,f16.10)") " The multicenter bond order:",bndord
				write(*,"(a,f16.10)") " The normalized multicenter bond order:",bndord/abs(bndord) * (abs(bndord)**(1D0/nbndcen))
			end if
		else !Open shell
            write(*,*) "Calculating based on alpha density matrix..."
			call calcmultibndord(nbndcen,cenind,DMNAOa,numNAO,bndordalpha)
            write(*,*) "Calculating based on beta density matrix..."
			call calcmultibndord(nbndcen,cenind,DMNAOb,numNAO,bndordbeta)
            write(*,*) "Calculating based on mixed alpha&beta density matrix..."
			call calcmultibndord(nbndcen,cenind,DMNAO,numNAO,bndordmix)
			bndordalpha=bndordalpha*2**(nbndcen-1)
			bndordbeta=bndordbeta*2**(nbndcen-1)
			totbndorder=bndordalpha+bndordbeta
			if (nbndcen==2) then
				write(*,"(a,f16.10)") " The bond order from alpha density matrix:",bndordalpha
				write(*,"(a,f16.10)") " The bond order from beta density matrix: ",bndordbeta
				write(*,"(a,f16.10)") " The sum of above two terms:",bndordalpha+bndordbeta
				write(*,"(a,f16.10)") " The bond order from mixed alpha&beta density matrix: ",bndordmix
			else
				write(*,"(a,f13.7)") " The multicenter bond order from alpha density matrix:",bndordalpha
				write(*,"(a,f13.7)") " The multicenter bond order from beta density matrix: ",bndordbeta
				write(*,"(a,f13.7)") " The sum of multicenter bond order from alpha and beta parts:    ",totbndorder
				write(*,"(a,f13.7)") " Above result in normalized form:",totbndorder/abs(totbndorder) * (abs(totbndorder)**(1D0/nbndcen))
				write(*,"(a,f13.7)") " The multicenter bond order from mixed alpha&beta density matrix:",bndordmix
				write(*,"(a,f13.7)") " Above result in normalized form:",bndordmix/abs(bndordmix) * (abs(bndordmix)**(1D0/nbndcen))
			end if
		end if
	end if
end do
end subroutine



!------ General routine directly calculates two- or multi-center bond order without complex things
!This is a wrapper of subroutine "calcmultibndord_do" for returning different definitions of multi-center bond order
!Shared by subroutine multicenter, multicenterNAO, AV1245 and others
!MCBOtype=0, return the MCBO in usual manner
!MCBOtype=1, return the averaged result of positive order and reverse order of inputted atoms
!MCBOtype=2, return the MCBO calculated as Eq. 9 of the AV1245 paper, namely taking all permutation into account
!Note that for open-shell cases, the returned result should then be multiplied by a proper factor
!  Input variables:
!nbndcen: Actual number of atoms to be calculated
!PSmat: Commonly constructed as e.g. matmul(Ptot,Sbas)
!cenind: Atomic indices, must be size of 2000
!matdim: Commonly is nbasis
subroutine calcmultibndord(nbndcen,cenind,PSmat,matdim,result)
use defvar
use util
implicit real*8 (a-h,o-z)
integer nbndcen,cenind(2000),cenindtmp(2000),matdim
real*8 PSmat(matdim,matdim),result
integer,allocatable :: allperm(:,:)

if (iMCBOtype==0) then
    call calcmultibndord_do(nbndcen,cenind,PSmat,matdim,result)
else if (iMCBOtype==1) then
    call calcmultibndord_do(nbndcen,cenind,PSmat,matdim,result1)
    do i=1,nbndcen !Reverse order
        cenindtmp(nbndcen-i+1)=cenind(i)
    end do
    call calcmultibndord_do(nbndcen,cenindtmp,PSmat,matdim,result2)
    result=(result1+result2)/2
else if (iMCBOtype==2) then
    nperm=ft(nbndcen)
    allocate(allperm(nperm,nbndcen))
    call fullarrange(allperm,nperm,nbndcen) !Generate all possible permutation sequence
    result=0
    !$OMP PARALLEL DO SHARED(result) PRIVATE(iperm,cenindtmp,resulttmp) schedule(dynamic) NUM_THREADS(nthreads)
    do iperm=1,nperm
        cenindtmp(1:nbndcen)=cenind(allperm(iperm,:))
        call calcmultibndord_do(nbndcen,cenindtmp,PSmat,matdim,resulttmp)
        !$OMP CRITICAL
        result=result+resulttmp
        !$OMP END CRITICAL
    end do
    !$OMP END PARALLEL DO
    result=result/(2*nbndcen)
end if
end subroutine



!!------- Actual working horse for multi-center index calculation
subroutine calcmultibndord_do(nbndcen,cenind,PSmat,matdim,result)
use defvar
implicit real*8 (a-h,o-z)
integer nbndcen,cenind(2000),matdim !Can maximally deal with 2000 centers
real*8 PSmat(matdim,matdim),result
real*8,allocatable :: mat1(:,:),mat2(:,:)

result=0
if (nbndcen==2) then !Special case, only two atoms
	do ib=basstart(cenind(2)),basend(cenind(2))
		do ia=basstart(cenind(1)),basend(cenind(1))
	        result=result+PSmat(ia,ib)*PSmat(ib,ia)
		end do
	end do
    return
end if

allocate(mat1(matdim,matdim),mat2(matdim,matdim))

!jatm is the atom index to be looped and summed up in each time of contraction
!mat1 and mat2 are two matrices used alternately to perform tensor contraction
iatm=nbndcen-1
katm=1
kbeg=basstart(cenind(katm))
kend=basend(cenind(katm))
do icontract=1,nbndcen-2
    !write(*,"(' Doing contraction',i3)") icontract
    ibeg=basstart(cenind(iatm))
    iend=basend(cenind(iatm))
    jatm=iatm+1
    jbeg=basstart(cenind(jatm))
    jend=basend(cenind(jatm))
    if (icontract==1) then !Initialize
        icalc=1
        mat2=PSmat
    end if
    
    if (icalc==1) then
        do ibas=ibeg,iend
            do kbas=kbeg,kend
                mat1(ibas,kbas)=sum(PSmat(ibas,jbeg:jend)*mat2(jbeg:jend,kbas))
            end do
        end do
        icalc=2
    else if (icalc==2) then
        do ibas=ibeg,iend
            do kbas=kbeg,kend
                mat2(ibas,kbas)=sum(PSmat(ibas,jbeg:jend)*mat1(jbeg:jend,kbas))
            end do
        end do
        icalc=1
    end if
    iatm=iatm-1
end do

result=0
do ibas=basstart(cenind(1)),basend(cenind(1))
    jbeg=basstart(cenind(2))
    jend=basend(cenind(2))
    if (icalc==1) then
        result=result+sum(PSmat(ibas,jbeg:jend)*mat2(jbeg:jend,ibas))
    else if (icalc==2) then
        result=result+sum(PSmat(ibas,jbeg:jend)*mat1(jbeg:jend,ibas))
    end if
end do
end subroutine

!Extremely SLOW, foolish, lengthy code! In addition, compiling this code is very slow under ifort with O1 or O2
!!---- The actual working horse for multi-center bond order calculation
!subroutine calcmultibndord_do(nbndcen,cenind,PSmat,matdim,result)
!use defvar
!implicit real*8 (a-h,o-z)
!integer nbndcen,cenind(12),matdim
!real*8 PSmat(matdim,matdim),result
!
!result=0D0
!if (nbndcen==2) then
!	do ib=basstart(cenind(2)),basend(cenind(2))
!		do ia=basstart(cenind(1)),basend(cenind(1))
!	result=result+PSmat(ia,ib)*PSmat(ib,ia)
!		end do
!	end do
!else if (nbndcen==3) then
!	do ic=basstart(cenind(3)),basend(cenind(3))
!		do ib=basstart(cenind(2)),basend(cenind(2))
!			do ia=basstart(cenind(1)),basend(cenind(1))
!	result=result+PSmat(ia,ib)*PSmat(ib,ic)*PSmat(ic,ia)
!			end do
!		end do
!	end do
!else if (nbndcen==4) then
!	do id=basstart(cenind(4)),basend(cenind(4))
!		do ic=basstart(cenind(3)),basend(cenind(3))
!			do ib=basstart(cenind(2)),basend(cenind(2))
!				do ia=basstart(cenind(1)),basend(cenind(1))
!	result=result+PSmat(ia,ib)*PSmat(ib,ic)*PSmat(ic,id)*PSmat(id,ia)
!				end do
!			end do
!		end do
!	end do
!else if (nbndcen==5) then
!	do ie=basstart(cenind(5)),basend(cenind(5))
!		do id=basstart(cenind(4)),basend(cenind(4))
!			do ic=basstart(cenind(3)),basend(cenind(3))
!				do ib=basstart(cenind(2)),basend(cenind(2))
!					do ia=basstart(cenind(1)),basend(cenind(1))
!	result=result+PSmat(ia,ib)*PSmat(ib,ic)*PSmat(ic,id)*PSmat(id,ie)*PSmat(ie,ia)
!					end do
!				end do
!			end do
!		end do
!	end do
!else if (nbndcen==6) then
!	do i_f=basstart(cenind(6)),basend(cenind(6))
!		do ie=basstart(cenind(5)),basend(cenind(5))
!			do id=basstart(cenind(4)),basend(cenind(4))
!				do ic=basstart(cenind(3)),basend(cenind(3))
!					do ib=basstart(cenind(2)),basend(cenind(2))
!						do ia=basstart(cenind(1)),basend(cenind(1))
!	result=result+PSmat(ia,ib)*PSmat(ib,ic)*PSmat(ic,id)*PSmat(id,ie)*PSmat(ie,i_f)*PSmat(i_f,ia)
!						end do
!					end do
!				end do
!			end do
!		end do
!	end do
!else if (nbndcen==7) then
!	itmp=0
!	ntot=basend(cenind(7))-basstart(cenind(7))+1
!	do i_g=basstart(cenind(7)),basend(cenind(7))
!		call showprog(itmp,ntot)
!		do i_f=basstart(cenind(6)),basend(cenind(6))
!			do ie=basstart(cenind(5)),basend(cenind(5))
!				do id=basstart(cenind(4)),basend(cenind(4))
!					do ic=basstart(cenind(3)),basend(cenind(3))
!						do ib=basstart(cenind(2)),basend(cenind(2))
!							do ia=basstart(cenind(1)),basend(cenind(1))
!	result=result+PSmat(ia,ib)*PSmat(ib,ic)*PSmat(ic,id)*PSmat(id,ie)*PSmat(ie,i_f)*PSmat(i_f,i_g)*PSmat(i_g,ia)
!							end do
!						end do
!					end do
!				end do
!			end do
!		end do
!		itmp=itmp+1
!	end do
!else if (nbndcen==8) then
!	itmp=0
!	ntot=basend(cenind(8))-basstart(cenind(8))+1
!	do i_h=basstart(cenind(8)),basend(cenind(8))
!		call showprog(itmp,ntot)
!		do i_g=basstart(cenind(7)),basend(cenind(7))
!			do i_f=basstart(cenind(6)),basend(cenind(6))
!				do ie=basstart(cenind(5)),basend(cenind(5))
!					do id=basstart(cenind(4)),basend(cenind(4))
!						do ic=basstart(cenind(3)),basend(cenind(3))
!							do ib=basstart(cenind(2)),basend(cenind(2))
!								do ia=basstart(cenind(1)),basend(cenind(1))
!	result=result+PSmat(ia,ib)*PSmat(ib,ic)*PSmat(ic,id)*PSmat(id,ie)*PSmat(ie,i_f)*PSmat(i_f,i_g)*PSmat(i_g,i_h)*PSmat(i_h,ia)
!								end do
!							end do
!						end do
!					end do
!				end do
!			end do
!		end do
!		itmp=itmp+1
!	end do
!else if (nbndcen==9) then
!	itmp=0
!	ntot=basend(cenind(9))-basstart(cenind(9))+1
!	do i_i=basstart(cenind(9)),basend(cenind(9))
!		call showprog(itmp,ntot)
!		do i_h=basstart(cenind(8)),basend(cenind(8))
!			do i_g=basstart(cenind(7)),basend(cenind(7))
!				do i_f=basstart(cenind(6)),basend(cenind(6))
!					do ie=basstart(cenind(5)),basend(cenind(5))
!						do id=basstart(cenind(4)),basend(cenind(4))
!							do ic=basstart(cenind(3)),basend(cenind(3))
!								do ib=basstart(cenind(2)),basend(cenind(2))
!									do ia=basstart(cenind(1)),basend(cenind(1))
!	result=result+PSmat(ia,ib)*PSmat(ib,ic)*PSmat(ic,id)*PSmat(id,ie)*PSmat(ie,i_f)*PSmat(i_f,i_g)*PSmat(i_g,i_h)*PSmat(i_h,i_i)*PSmat(i_i,ia)
!									end do
!								end do
!							end do
!						end do
!					end do
!				end do
!			end do
!		end do
!		itmp=itmp+1
!	end do
!else if (nbndcen==10) then
!	itmp=0
!	ntot=basend(cenind(10))-basstart(cenind(10))+1
!	do i_j=basstart(cenind(10)),basend(cenind(10))
!		call showprog(itmp,ntot)
!		do i_i=basstart(cenind(9)),basend(cenind(9))
!			do i_h=basstart(cenind(8)),basend(cenind(8))
!				do i_g=basstart(cenind(7)),basend(cenind(7))
!					do i_f=basstart(cenind(6)),basend(cenind(6))
!						do ie=basstart(cenind(5)),basend(cenind(5))
!							do id=basstart(cenind(4)),basend(cenind(4))
!								do ic=basstart(cenind(3)),basend(cenind(3))
!									do ib=basstart(cenind(2)),basend(cenind(2))
!										do ia=basstart(cenind(1)),basend(cenind(1))
!	result=result+PSmat(ia,ib)*PSmat(ib,ic)*PSmat(ic,id)*PSmat(id,ie)*PSmat(ie,i_f)*PSmat(i_f,i_g)*PSmat(i_g,i_h)*PSmat(i_h,i_i)*PSmat(i_i,i_j)*PSmat(i_j,ia)
!										end do
!									end do
!								end do
!							end do
!						end do
!					end do
!				end do
!			end do
!		end do
!		itmp=itmp+1
!	end do
!else if (nbndcen==11) then
!	itmp=0
!	ntot=( basend(cenind(11))-basstart(cenind(11))+1 ) * ( basend(cenind(10))-basstart(cenind(10))+1 )
!	do i_k=basstart(cenind(11)),basend(cenind(11))
!		do i_j=basstart(cenind(10)),basend(cenind(10))
!			call showprog(itmp,ntot)
!			do i_i=basstart(cenind(9)),basend(cenind(9))
!				do i_h=basstart(cenind(8)),basend(cenind(8))
!					do i_g=basstart(cenind(7)),basend(cenind(7))
!						do i_f=basstart(cenind(6)),basend(cenind(6))
!							do ie=basstart(cenind(5)),basend(cenind(5))
!								do id=basstart(cenind(4)),basend(cenind(4))
!									do ic=basstart(cenind(3)),basend(cenind(3))
!										do ib=basstart(cenind(2)),basend(cenind(2))
!											do ia=basstart(cenind(1)),basend(cenind(1))
!	result=result+PSmat(ia,ib)*PSmat(ib,ic)*PSmat(ic,id)*PSmat(id,ie)*PSmat(ie,i_f)*PSmat(i_f,i_g)*PSmat(i_g,i_h)*PSmat(i_h,i_i)*PSmat(i_i,i_j)*PSmat(i_j,i_k)*PSmat(i_k,ia)
!											end do
!										end do
!									end do
!								end do
!							end do
!						end do
!					end do
!				end do
!			end do
!			itmp=itmp+1
!		end do
!	end do
!else if (nbndcen==12) then
!	itmp=0
!	ntot=( basend(cenind(12))-basstart(cenind(12))+1 ) * ( basend(cenind(11))-basstart(cenind(11))+1 ) * ( basend(cenind(10))-basstart(cenind(10))+1 )
!	do i_l=basstart(cenind(12)),basend(cenind(12))
!		do i_k=basstart(cenind(11)),basend(cenind(11))
!			do i_j=basstart(cenind(10)),basend(cenind(10))
!				call showprog(itmp,ntot)
!				do i_i=basstart(cenind(9)),basend(cenind(9))
!					do i_h=basstart(cenind(8)),basend(cenind(8))
!						do i_g=basstart(cenind(7)),basend(cenind(7))
!							do i_f=basstart(cenind(6)),basend(cenind(6))
!								do ie=basstart(cenind(5)),basend(cenind(5))
!									do id=basstart(cenind(4)),basend(cenind(4))
!										do ic=basstart(cenind(3)),basend(cenind(3))
!											do ib=basstart(cenind(2)),basend(cenind(2))
!												do ia=basstart(cenind(1)),basend(cenind(1))
!	result=result+PSmat(ia,ib)*PSmat(ib,ic)*PSmat(ic,id)*PSmat(id,ie)*PSmat(ie,i_f)*PSmat(i_f,i_g)*PSmat(i_g,i_h)*PSmat(i_h,i_i)*PSmat(i_i,i_j)*PSmat(i_j,i_k)*PSmat(i_k,i_l)*PSmat(i_l,ia)
!												end do
!											end do
!										end do
!									end do
!								end do
!							end do
!						end do
!					end do
!				end do
!				itmp=itmp+1
!			end do
!		end do
!	end do
!end if
!if (nbndcen>=7) then
!    call showprog(ntot,ntot)
!    write(*,*)
!end if
!end subroutine




!------------------------------------------------------------------------------------------------
!--------- Generate Bq position for calculating NICS_ZZ, and obtain NICS_ZZ for non-planar system
!------------------------------------------------------------------------------------------------
subroutine NICS_ZZ
use util
use defvar
implicit real*8 (a-h,o-z)
character c1000*1000,c2000tmp*2000,c200*200
integer,allocatable :: tmparr(:)
real*8 hesstmp(3,3)
write(*,*) "Input center coordinate of the ring (in Angstrom), e.g. 2.0,2.4,1.1"
write(*,*) "Note 1: If use Bohr as unit, the first letter should be ""b"", e.g. b3.0,3.8,2.2"
write(*,"(a)") " Note 2: If press ENTER button directly, the geometric center of the atoms inputted in the next stage will be employed as the ring center"
read(*,"(a)") c1000
if (c1000(1:1)=='b') then
	read(c1000(2:),*) tmpx,tmpy,tmpz
else if (c1000==" ") then
    continue
else
	read(c1000,*) tmpx,tmpy,tmpz
	tmpx=tmpx/b2a
	tmpy=tmpy/b2a
	tmpz=tmpz/b2a
end if

write(*,*) "Input indices of at least three atoms in the ring to fit a plane"
write(*,*) "For example: 2,3,7-10,15"
read(*,"(a)") c2000tmp
call str2arr(c2000tmp,ntmp)
allocate(tmparr(ntmp))
call str2arr(c2000tmp,ntmp,tmparr)
call ptsfitplane(tmparr,ntmp,xnor,ynor,znor,rnouse,rmsfit)
write(*,"(' RMS error of the plane fitting:',f12.6,' Angstrom')") rmsfit*b2a
facnorm=sqrt(xnor**2+ynor**2+znor**2)
xnor=xnor/facnorm !Normalize normal vector, then (xnor,ynor,znor) is the unit vector normal to the fitted plane
ynor=ynor/facnorm
znor=znor/facnorm
write(*,"(' The unit normal vector is',3f14.8)") xnor,ynor,znor

if (c1000==" ") then
    tmpx=sum(a(tmparr)%x)/ntmp
    tmpy=sum(a(tmparr)%y)/ntmp
    tmpz=sum(a(tmparr)%z)/ntmp
    write(*,"(' The ring center is',3f12.5,' Angstrom')") tmpx*b2a,tmpy*b2a,tmpz*b2a
end if
write(*,*)
write(*,"(a)") " The X,Y,Z coordinate of the points below and above 1 Angstrom of the plane from the point you defined, respectively:"
write(*,"(3f16.10,' Angstrom')") (tmpx-xnor/b2a)*b2a,(tmpy-ynor/b2a)*b2a,(tmpz-znor/b2a)*b2a
write(*,"(3f16.10,' Angstrom')") (tmpx+xnor/b2a)*b2a,(tmpy+ynor/b2a)*b2a,(tmpz+znor/b2a)*b2a
write(*,*)
write(*,"(a)") " Now input magnetic shielding tensor outputted by your ab-initio program, then Multiwfn will calculate the shielding value in the direction perpendicular to the plane. &
&You can also input ""q"" to return"
! If you are a Gaussian user, you can also directly copy NMR shielding tensor (such as below) from Gaussian output file to present window
! (Note that this is not always a symmetric matrix)
!    XX=     6.2246   YX=   -54.8190   ZX=    94.7322
!    XY=    -3.1233   YY=    51.8304   ZY=     4.0216
!    XZ=    96.6247   YZ=    38.6474   ZZ=    94.4768
write(*,*) "Input XX,YX,ZX component of the tensor, e.g. 12.5150,-2.3289,3.7151"
read(*,"(a)") c1000
if (index(c1000,'q')/=0) then
	return
else if (index(c1000,"XX")==0) then
	read(c1000,*) hesstmp(1,1),hesstmp(1,2),hesstmp(1,3)
	write(*,*) "Input XY,YY,ZY of the tensor, e.g. -2.3289,10.0169,-2.2232"
	read(*,*) hesstmp(2,1),hesstmp(2,2),hesstmp(2,3)
	write(*,*) "Input XZ,YZ,ZZ of the tensor, e.g. 3.7151,-2.2232,12.1699"
	read(*,*) hesstmp(3,1),hesstmp(3,2),hesstmp(3,3)
else
	read(c1000,*) c200,hesstmp(1,1),c200,hesstmp(1,2),c200,hesstmp(1,3)
	read(*,"(a)") c1000	
	read(c1000,*) c200,hesstmp(2,1),c200,hesstmp(2,2),c200,hesstmp(2,3)
	read(*,"(a)") c1000			
	read(c1000,*) c200,hesstmp(3,1),c200,hesstmp(3,2),c200,hesstmp(3,3)
end if
write(*,*) "The magnetic shielding tensor you inputted is:"
write(*,"(' XX=',f12.6,'   YX=',f12.6,'   ZX=',f12.6)") hesstmp(1,:)
write(*,"(' XY=',f12.6,'   YY=',f12.6,'   ZY=',f12.6)") hesstmp(2,:)
write(*,"(' XZ=',f12.6,'   YZ=',f12.6,'   ZZ=',f12.6)") hesstmp(3,:)
!This part can also use "function prjmat" to evaluate
shieldperpen=xnor*xnor*hesstmp(1,1)+xnor*ynor*hesstmp(1,2)+xnor*znor*hesstmp(1,3)+&
			 ynor*xnor*hesstmp(2,1)+ynor*ynor*hesstmp(2,2)+ynor*znor*hesstmp(2,3)+&
			 znor*xnor*hesstmp(3,1)+znor*ynor*hesstmp(3,2)+znor*znor*hesstmp(3,3)
write(*,"(' The shielding value normal to the plane is',f20.10)") shieldperpen
write(*,"(' The NICS_ZZ value is thus',f20.10,/)") -shieldperpen
end subroutine




!-------------------------------------------------------
!--------- NICS-1D scan curve map and integral ---------
!-------------------------------------------------------
subroutine NICS_1D
use defvar
use util
use plot
implicit real*8 (a-h,o-z)
real*8 endpt1(3),endpt2(3),normalvec(3),uvec(3),cenpos(3),tmpvec(3)
character c80tmp*80,c2000tmp*2000,graphformat_old*4
integer,allocatable :: tmparr(:)
integer npt !Number of ghost atoms
real*8,allocatable :: ptxyz(:,:) !XYZ of scanning points, ptpos(3,npt)
real*8,allocatable :: ptpos(:) !Relative position of scanning points. In the case of inputting two points, relative to the first one. Case of relative to plane, relative to plane center
real*8,allocatable :: pttens(:,:,:) !pttens(1:3,1:3,ipt) is 3*3 NICS tensor of ipt (negative of magnetic shielding tensor)
real*8,allocatable :: ptNICS(:) !Specific component value of NICS of scanning points
real*8,allocatable :: ptNICSiso(:),ptNICSaniso(:) !Isotropic and anisotropic NICS of scanning points
real*8,allocatable :: compin(:),compout(:) !In-plane and out-of-plane components of NICS

write(*,*)
call menutitle("NICS-1D scan and integral",10,1)
write(*,*) "0 Return"
write(*,*) "Choose the way of defining the two end points of the line for scanning"
write(*,*) "1 Directly input Cartesian coordinates of two end points"
write(*,"(a)") " 2 The two end points are above and below the center of a plane fitted for specific atoms, and the line perpendicularly passes through their center"
read(*,*) iway

if (iway==0) then
    return
else if (iway==1) then
    write(*,*) "Input X,Y,Z of the first end point in Angstrom, e.g. 3.2,0.1,-9.5"
    read(*,*) endpt1(:)
    endpt1(:)=endpt1(:)/b2a
    write(*,*) "Input X,Y,Z of the second end point in Angstrom, e.g. 3.2,0.1,-9.5"
    read(*,*) endpt2(:)
    endpt2(:)=endpt2(:)/b2a
    tmpvec=endpt2-endpt1
    uvec=tmpvec/dsqrt(sum(tmpvec**2))
else
    write(*,*) "Input the atoms constituting the plane, e.g. 1-3,9,10"
    read(*,"(a)") c2000tmp
    call str2arr(c2000tmp,ntmp)
    allocate(tmparr(ntmp))
    call str2arr(c2000tmp,ntmp,tmparr)
    normalvec=0
    call ptsfitplane(tmparr,ntmp,normalvec(1),normalvec(2),normalvec(3),rnouse,rmsfit)
    uvec=normalvec/dsqrt(sum(normalvec**2))
    write(*,"(' Unit normal vector of fitted plane:',3f10.5)") uvec(:)
    write(*,*)
    write(*,*) "Input X,Y,Z of ring center in Angstrom, e.g. 3.2,1.3,-2.1"
    write(*,*) "If press ENTER button directly, geometric center will be used"
    read(*,"(a)") c2000tmp
    if (c2000tmp==" ") then
        cenpos(1)=sum(a(tmparr(:))%x)/ntmp
        cenpos(2)=sum(a(tmparr(:))%y)/ntmp
        cenpos(3)=sum(a(tmparr(:))%z)/ntmp
        write(*,"(' Center:',3f10.5,' Angstrom')") cenpos*b2a
    else
        read(c2000tmp,*) cenpos(:)
    end if
    write(*,"(/,a)") " Input distance between the point below the plane and the plane center in Angstrom"
    write(*,*) "For example, 9.8"
    write(*,*) "If press ENTER button directly, 10 Angstrom will be used, which is usually sufficient"
    read(*,"(a)") c80tmp
    if (c80tmp==" ") then
		distbelow=10
    else
	    read(c80tmp,*) distbelow
    end if
    distbelow=distbelow/b2a
    endpt1(:)=cenpos(:)-distbelow*uvec(:)
    write(*,"(a)") " Input distance between the point above the plane and the plane center in Angstrom"
    write(*,*) "For example, 9.8"
    write(*,*) "If press ENTER button directly, 10 Angstrom will be used, which is usually sufficient"
    read(*,"(a)") c80tmp
    if (c80tmp==" ") then
		distabove=10
    else
	    read(c80tmp,*) distabove
    end if
    distabove=distabove/b2a
    endpt2(:)=cenpos(:)+distabove*uvec(:)
    write(*,"(' Starting point:',3f10.5,' Angstrom')") endpt1(:)*b2a
    write(*,"(' Ending point:  ',3f10.5,' Angstrom')") endpt2(:)*b2a
end if

write(*,*)
write(*,*) "How many points evenly distributing in the scanning line? e.g. 50"
npttmp=nint(dsqrt(sum((endpt2-endpt1)**2))*b2a/0.1)
write(*,"(a,i6,a)") " If press ENTER button directly,",npttmp," points will be used, which is fine enough"
read(*,"(a)") c80tmp
if (c80tmp==" ") then
	npt=npttmp
else
	read(c80tmp,*) npt
end if

allocate(ptxyz(3,npt),ptpos(npt),compin(npt),compout(npt))
tmpvec(:)=endpt2(:)-endpt1(:)
dist=dsqrt(sum(tmpvec(:)**2))
spacing=dist/(npt-1)
tmpvec=tmpvec/dsqrt(sum(tmpvec**2))
do ipt=1,npt
    ptxyz(:,ipt)=endpt1(:)+(ipt-1)*spacing*tmpvec(:)
    if (iway==1) then
        ptpos(ipt)=(ipt-1)*spacing
    else if (iway==2) then
        ptpos(ipt)=(ipt-1)*spacing-distbelow
    end if
    !write(*,"(i5,3f12.6)") ipt,ptxyz(:,ipt)*b2a
end do

do while(.true.)
    write(*,*)
    write(*,*) "0 Exit"
    write(*,*) "1 Generate Gaussian input file for NICS-1D scanning"
    write(*,*) "2 Load Gaussian output file of NICS-1D scanning"
    read(*,*) isel

    if (isel==0) then
        return
    else if (isel==1) then
        write(*,*) "Input the path of Gaussian template file of performing NMR task"
        write(*,*) "e.g. D:\Aqours\Mari\shiny.gjf"
        write(*,"(a)") " Note: In this file, the coordinate part should be recorded as [geometry], which will be automatically replaced with current geometry"
        do while(.true.)
	        read(*,"(a)") c2000tmp
	        inquire(file=c2000tmp,exist=alive)
	        if (alive) exit
	        write(*,*) "Cannot find the file, input again!"
        end do

        open(10,file=c2000tmp,status="old")
        open(11,file="NICS_1D.gjf",status="replace")
        do while (.true.)
            read(10,"(a)",iostat=ierror) c2000tmp
            if (ierror/=0) exit
            if (index(c2000tmp,"#")/=0) then
                if (index(c2000tmp,"geom=conn")==0) then
                    write(11,"(a)") trim(c2000tmp)//" geom=connectivity"
                else
                    write(11,"(a)") trim(c2000tmp)
                end if
            else if (index(c2000tmp,"[geometry]")/=0) then
                do iatm=1,ncenter
                    write(11,"(a,3f12.6)") ind2name(a(iatm)%index),a(iatm)%x*b2a,a(iatm)%y*b2a,a(iatm)%z*b2a
                end do
                do ipt=1,npt
                    write(11,"('Bq',3f12.6)") ptxyz(:,ipt)*b2a
                end do
                write(11,*)
                do itmp=1,ncenter+npt
                    write(11,"(i6)") itmp
                end do
            else
                write(11,"(a)") trim(c2000tmp)
            end if
        end do
        write(11,*)
        write(11,*)
        close(10)
        close(11)
        write(*,"(a)") " NICS_1D.gjf has been generated in current folder! Please check it, and then run it by Gaussian manually"
    else if (isel==2) then
        write(*,*) "Input path of Gaussian output file of NICS-1D scanning task"
        write(*,*) "e.g. D:\Aqours\Mari\shiny.out"
        do while(.true.)
	        read(*,"(a)") c2000tmp
	        inquire(file=c2000tmp,exist=alive)
	        if (alive) exit
	        write(*,*) "Cannot find the file, input again!"
        end do
        exit
    end if
end do

!Load shielding tensor of ghost atoms
open(10,file=c2000tmp,status="old")
call loclabel(10,"Isotropic =",ifound)
if (ifound==0) then
	close(10)
    write(*,"(a)") " Error: Unable to find magnetic shielding tensor in this file! Please check keywords. Press ENTER button to return"
    read(*,*)
    return
end if
allocate(pttens(3,3,npt),ptNICSiso(npt),ptNICSaniso(npt))
call loclabel(10,"Bq",ifound,0)
do ipt=1,npt
    write(*,"(' Loading Bq',i8)") ipt
	read(10,"(a)") c80tmp
    read(c80tmp(26:),*) ptNICSiso(ipt)
    read(c80tmp(52:),*) ptNICSaniso(ipt)
    read(10,"(6x,f11.4,6x,f11.4,6x,f11.4)") pttens(1,1,ipt),pttens(1,2,ipt),pttens(1,3,ipt)
    read(10,"(6x,f11.4,6x,f11.4,6x,f11.4)") pttens(2,1,ipt),pttens(2,2,ipt),pttens(2,3,ipt)
    read(10,"(6x,f11.4,6x,f11.4,6x,f11.4)") pttens(3,1,ipt),pttens(3,2,ipt),pttens(3,3,ipt)
    read(10,*)
end do
close(10)
pttens=-pttens
ptNICSiso=-ptNICSiso
write(*,*) "Loading finished!"

allocate(ptNICS(npt))
ptNICS=0
do ipt=1,npt !By default, take the component along the scanning line
    ptNICS(ipt)=prjmat(pttens(:,:,ipt),uvec(:))
end do
icomp=4

do while(.true.)
    write(*,*)
    call menutitle("Post-processing menu",10,1)
    write(*,*) "-3 Invert direction of X-axis"
    write(*,*) "-2 Multiply NICS data by a factor"
    if (icomp==-1) write(*,*) "-1 Select component of NICS, current: Anisotropy"
    if (icomp==0) write(*,*) "-1 Select component of NICS, current: Isotropy"
    if (icomp==1) write(*,*) "-1 Select component of NICS, current: XX component"
    if (icomp==2) write(*,*) "-1 Select component of NICS, current: YY component"
    if (icomp==3) write(*,*) "-1 Select component of NICS, current: ZZ component"
    if (icomp==4) write(*,*) "-1 Select component of NICS, current: Along the scanning line"
    if (icomp==5) write(*,*) "-1 Select component of NICS, current: Along an inputted vector"
    write(*,*) "0 Exit to main menu"
    write(*,*) "1 Plot NICS curve along the line"
    write(*,*) "2 Save image file of NICS curve along the line"
    write(*,*) "3 Export NICS curve data along the line"
    write(*,*) "4 Calculate integral of NICS along the line"
    write(*,*) "5 Find minima and maxima along NICS curve"
    write(*,*) "6 Calculate FiPC-NICS"
    read(*,*) isel
    
    if (isel==0) then
        return
        
    else if (isel==-3) then
		do ipt=1,floor(npt/2D0)
			tmpval=ptpos(ipt)
            ptpos(ipt)=ptpos(npt+1-ipt)
            ptpos(npt+1-ipt)=tmpval
			tmpvec(:)=ptxyz(:,ipt)
            ptxyz(:,ipt)=ptxyz(:,npt+1-ipt)
            ptxyz(:,npt+1-ipt)=tmpvec(:)
        end do
        write(*,*) "Done!"
        
    else if (isel==-2) then
        write(*,*) "Input the value to be multiplied to NICS data, e.g. 2.5"
        write(*,*) "Obviously, if you input -1, then the sign of NICS will be inverted"
        read(*,*) tmpval
        ptNICS=ptNICS*tmpval
        pttens=pttens*tmpval
        write(*,*) "Done!"
        
    else if (isel==-1) then
        write(*,*) "Please choose the NICS component:"
        write(*,*) "-1 Anisotropy"
        write(*,*) " 0 Isotropy"
        write(*,*) " 1 XX component"
        write(*,*) " 2 YY component"
        write(*,*) " 3 ZZ component"
        write(*,*) " 4 Along the scanning line"
        write(*,*) " 5 Along an inputted vector"
        read(*,*) icomp
        if (icomp==-1) then
            ptNICS(:)=ptNICSaniso(:)
        else if (icomp==0) then
            ptNICS(:)=ptNICSiso(:)
        else if (icomp==1) then
            ptNICS(:)=pttens(1,1,:)
        else if (icomp==2) then
            ptNICS(:)=pttens(2,2,:)
        else if (icomp==3) then
            ptNICS(:)=pttens(3,3,:)
        else if (icomp==4) then
            ptNICS=0
            do ipt=1,npt
                ptNICS(ipt)=prjmat(pttens(:,:,ipt),uvec(:))
            end do
        else if (icomp==5) then
            write(*,*) "Input the vector, e.g. 3.5,0,-1.2"
            read(*,*) tmpvec(:)
            do ipt=1,npt
                ptNICS(ipt)=prjmat(pttens(:,:,ipt),tmpvec(:))
            end do
        end if
        write(*,*) "Done!"
        
    else if (isel==1.or.isel==2.or.isel==4) then
        rintval=sum(ptNICS(:))*spacing*b2a
        write(*,"(' Integral of NICS component:',f10.2,' ppm*Angstrom')") rintval
        if (isel==1.or.isel==2) then
            curvexmin=minval(ptpos(:))
            curvexmax=maxval(ptpos(:))
            tmpval=(maxval(ptNICS(:))-minval(ptNICS(:)))/10D0
            curveymin=floor(minval(ptNICS(:))-tmpval)
            curveymax=ceiling(maxval(ptNICS(:))+tmpval)
            stepx=nint((curvexmax-curvexmin)*b2a/10D0)
            stepy=nint((curveymax-curveymin)/10D0)
            ilenunit1D=2
            numdiglinex_old=numdiglinex
            numdigliney_old=numdigliney
            numdiglinex=1
            numdigliney=1
            if (isel==1) then
                call drawcurve(ptpos(:),ptNICS(:),npt,curvexmin,curvexmax,stepx,curveymin,curveymax,stepy,"show",0D0,0D0,"NICS (ppm)")
            else
                graphformat_old=graphformat
                graphformat="pdf "
                call setfil("NICS_1D.pdf") !The file name of saved image file may have been modified, recover to default one
                call drawcurve(ptpos(:),ptNICS(:),npt,curvexmin,curvexmax,stepx,curveymin,curveymax,stepy,"save",0D0,0D0,"NICS (ppm)")
                write(*,*) "Graphical file has been saved to NICS_1D.pdf in current folder"
                call setfil("dislin."//trim(graphformat)) !Recover to default one
            end if
            numdiglinex=numdiglinex_old
            numdigliney=numdigliney_old
            graphformat=graphformat_old
        end if
        
    else if (isel==3) then
        write(*,*) "Input path of the file to export, e.g. D:\Genjitsu\no\Yohane.txt"
        write(*,*) "If press ENTER button directly, data will be exported to NICS_1D.txt in current folder"
        read(*,"(a)") c2000tmp
        if (c2000tmp==" ") c2000tmp="NICS_1D.txt"
        open(10,file=c2000tmp,status="replace")
        do ipt=1,npt
            write(10,"(i6,4f12.6,f10.4)") ipt,ptxyz(:,ipt)*b2a,ptpos(ipt)*b2a,ptNICS(ipt)
        end do
        close(10)
        write(*,*) "Exporting finished!"
        write(*,*) "Column 1: Point index"
        write(*,*) "Column 2/3/4: X/Y/Z position of the point in Angstrom"
        write(*,*) "Column 5: Distance of the point relative to starting point in Angstrom"
        write(*,*) "Column 6: NICS data at the point"
        
    else if (isel==5) then
		call showcurveminmax(npt,ptpos(:),ptNICS(:),2)
        
    else if (isel==6) then !FiPC-NICS
        if (     abs(uvec(2))<1D-3.and.abs(uvec(3))<1D-3) then
			idir=1 !X scan
            write(*,*) "The scanning direction is found to be X"
        else if (abs(uvec(1))<1D-3.and.abs(uvec(3))<1D-3) then
			idir=2 !Y scan
            write(*,*) "The scanning direction is found to be Y"
        else if (abs(uvec(1))<1D-3.and.abs(uvec(2))<1D-3) then
			idir=3 !Z scan
            write(*,*) "The scanning direction is found to be Z"
        else
			write(*,"(a)") " Error: This function is only available when scanning direction is X or Y or Z, however, the current scanning direction does not belong to any of them"
            write(*,*) "Press ENTER button to return"
			read(*,*)
            cycle
        end if
        open(10,file="FiPC-NICS.txt",status="replace")
		do ipt=1,npt
            if (idir==1) then
				compin(ipt)=(pttens(2,2,ipt)+pttens(3,3,ipt))/3D0
				compout(ipt)=pttens(1,1,ipt)/3D0
            else if (idir==2) then
				compin(ipt)=(pttens(1,1,ipt)+pttens(3,3,ipt))/3D0
				compout(ipt)=pttens(2,2,ipt)/3D0
            else if (idir==3) then
				compin(ipt)=(pttens(1,1,ipt)+pttens(2,2,ipt))/3D0
				compout(ipt)=pttens(3,3,ipt)/3D0
            end if
			write(10,"(i5,f10.3,2f12.6)") ipt,ptpos(ipt)*b2a,compin(ipt),compout(ipt)
		end do
		close(10)
        write(*,*)
        write(*,*) "FiPC-NICS.txt has been generated in current folder, meaning of each column:"
        write(*,*) "Column 1: Point index"
        write(*,*) "Column 2: Scanning distance in Angstrom"
        write(*,*) "Column 3: In-plane component of NICS"
        write(*,*) "Column 4: Out-of-plane component of NICS"
        !Determine position for evaluating FiPC-NICS
        do ipt=2,npt
			if (compin(ipt-1)*compin(ipt)<0) exit
        end do
        if (ipt==npt+1) then
			write(*,*)
			write(*,*) "Error: Unable to determine the position for evaluating FiPC-NICS!"
        else
			tmpval = compout(ipt-1) + (compout(ipt)-compout(ipt-1))*compin(ipt-1)/(compin(ipt-1)-compin(ipt))
            tmpr = ptpos(ipt-1) + (ptpos(ipt)-ptpos(ipt-1))*compin(ipt-1)/(compin(ipt-1)-compin(ipt))
			write(*,"(/,' FiPC-NICS is',f12.6,' ppm, at',f8.3,' Angstrom')") tmpval,tmpr*b2a
        end if
    end if
end do

end subroutine




!-----------------------------------------------------------------------------
!---------- Anisotropy of the induced current density (AICD) analysis --------
!-----------------------------------------------------------------------------
subroutine AICD
use iso_fortran_env, only: int32, real32
use defvar
use util
use GUI
use eri_mod, only: dp, RS_FULL, RS_LR, eri_env_t, eri_init, eri_free, eri_build_K_batch
implicit real*8 (a-h,o-z)
character :: wfxfile*200,outname*200,c200tmp*200,jobtitle*80,basefile*200
character(len=28),parameter :: scalname(5)=(/ "ACID (symmetric anisotropy) ", &
    "Full anisotropy             ", "Antisymmetric anisotropy    ", &
    "Isotropy (|tr(T)/3|)        ", "|J| (current magnitude)     " /)
integer :: natm_aicd,nwfx_mo,nwfx_prim,nact_mo
integer :: igridmode,iboxmode,igaugemode,iscaltype
integer :: gnx,gny,gnz,ntargetpts,iwall1,iwall2,ncenter_bak
integer :: ierr,ifound,isel,isub,ix,iy,iz,i
real*8 :: gspac,molext,def_isoval,def_olimit,act_elec
real*8 :: bmin(3),bmax(3),cmin(3),cmax(3),Bvec(3),gorg(3),gd(3)
integer,allocatable :: atmZ(:),wfx_pcen(:),wfx_ptyp(:),wfx_motype(:)
real*8,allocatable :: atmxyz(:,:),wfx_pexp(:),wfx_occ0(:),wfx_occ(:),wfx_ene(:),wfx_C7(:,:,:)
real(real32),allocatable :: Tgrid(:,:,:,:)
logical :: has_loaded,is_wfx_boot,has_ao_wfn,use_cpks
type(atomtype),allocatable :: a_bak(:)

write(*,*)
write(*,"(a)") " Citation of ACID/AICD: J. Phys. Chem. A 2001, 105, 3214; Chem. Rev. 2005, 105, 3758"

!Silently check if the file loaded at Multiwfn startup is a Gaussian CSGT .wfx file
is_wfx_boot=.false.
if (ifiletype==3.and.len_trim(filename)>0) then
    inquire(file=filename,exist=alive)
    if (alive) then
        open(10,file=filename,status="old",iostat=ierr)
        if (ierr==0) then
            call loclabel(10,"Lx Perturbed, CSGT",ifound)
            if (ifound==1) is_wfx_boot=.true.
            close(10)
        end if
    end if
end if

!Check if the loaded wavefunction has contracted AO basis & virtual MOs suitable for native CP-KS
has_ao_wfn=.false.
if (.not.is_wfx_boot.and.allocated(CObasa).and.nbasis>0.and.nshell>0.and.allocated(shtype).and.allocated(MOene)) then
    if ((wfntype==0.or.wfntype==1).and.(ifiletype==1.or.ifiletype==9.or.ifiletype==14.or.(ifiletype==10.and.isphergau==0))) then
        has_ao_wfn=.true.
    end if
end if

use_cpks=.false.
if (is_wfx_boot) then
    !Booted .wfx already contains CSGT perturbed orbitals: auto-load directly
    wfxfile=filename
else
    do while(.true.)
        write(*,*)
        write(*,*) "============= Anisotropy of the Induced Current Density (AICD) ============="
        write(*,*) "-1 Generate Gaussian input file (.gjf) for CSGT .wfx calculation"
        write(*,*) " 0 Return to previous menu"
        if (has_ao_wfn) then
            write(*,"(a)") "  1 Solve coupled CP-KS magnetic response directly from loaded wavefunction (no Gaussian NMR needed)"
            write(*,"(a)") "  2 Load external Gaussian CSGT .wfx file (output=(wfx,csgt))"
        else
            write(*,"(a)") "  1 Load Gaussian CSGT .wfx file (output=(wfx,csgt)) for AICD analysis"
        end if
        read(*,*) isel
        if (isel==0) then
            return
        else if (isel==-1) then
            call AICD_gengjf
        else if (has_ao_wfn.and.isel==1) then
            use_cpks=.true.
            wfxfile=filename
            exit
        else if ((.not.has_ao_wfn.and.isel==1).or.(has_ao_wfn.and.isel==2)) then
            write(*,*)
            write(*,"(a)") " Input path of Gaussian CSGT .wfx file, e.g. C:\calc\benzene_csgt.wfx"
            do while(.true.)
                read(*,"(a)") wfxfile
                inquire(file=wfxfile,exist=alive)
                if (alive) exit
                write(*,*) "Error: Cannot find this file, please input again"
            end do
            exit
        end if
    end do
end if

if (use_cpks) then
    call AICD_solve_cpks(jobtitle,natm_aicd,atmZ,atmxyz,nwfx_mo,nwfx_prim, &
        wfx_pcen,wfx_ptyp,wfx_pexp,wfx_occ0,wfx_occ,wfx_ene,wfx_motype,wfx_C7,has_loaded)
else
    call AICD_loadwfx(wfxfile,is_wfx_boot,jobtitle,natm_aicd,atmZ,atmxyz,nwfx_mo,nwfx_prim, &
        wfx_pcen,wfx_ptyp,wfx_pexp,wfx_occ0,wfx_occ,wfx_ene,wfx_motype,wfx_C7,has_loaded)
end if
if (.not.has_loaded) goto 900

call path2filename(wfxfile,basefile)
if (len_trim(basefile)==0) basefile="molecule"

!Default calculation and visualization parameters
igridmode=2      !1: target total grid points, 2: explicit uniform spacing (Bohr)
ntargetpts=100000
gspac=0.20D0
iboxmode=1       !1: molecule extent + extension distance, 2: custom box
molext=4.0D0
igaugemode=1     !1: CSGT (CTOCD-DZ2, Becke weights), 2: CTOCD-DZ1 (ipsocentric)
cmin=(/ minval(atmxyz(1,:))-molext, minval(atmxyz(2,:))-molext, minval(atmxyz(3,:))-molext /)
cmax=(/ maxval(atmxyz(1,:))+molext, maxval(atmxyz(2,:))+molext, maxval(atmxyz(3,:))+molext /)
Bvec=(/ 0D0, 0D0, 1D0 /)
iscaltype=1
def_isoval=0.05D0
def_olimit=0.028D0

!Parameter & calculation loop
do while(.true.)
    if (iboxmode==1) then
        do i=1,3
            bmin(i)=minval(atmxyz(i,:))-molext
            bmax(i)=maxval(atmxyz(i,:))+molext
        end do
    else
        bmin=cmin; bmax=cmax
    end if
    call AICD_calcgrid(igridmode,ntargetpts,gspac,bmin,bmax,gnx,gny,gnz,gorg,gd)

    write(*,*)
    write(*,*) "------------------- AICD Grid & Calculation Parameters -------------------"
    write(*,*) "-1 Exit AICD module"
    write(*,*) " 0 Start calculation and proceed to export/visualization"
    if (igridmode==1) then
        write(*,"(a,i8,a,i4,' x',i4,' x',i4,a,f6.3,' Bohr)')") &
            "  1 Grid resolution: ~",ntargetpts," pts -> ",gnx,gny,gnz," (spacing ",gd(1)
    else
        write(*,"(a,f6.3,a,i4,' x',i4,' x',i4,a,i8,' pts)')") &
            "  1 Grid resolution: spacing ",gspac," Bohr -> ",gnx,gny,gnz," (",gnx*gny*gnz
    end if
    if (iboxmode==1) then
        write(*,"(a,f5.2,' Bohr')") "  2 Bounding box: Molecule extent + ",molext
    else
        write(*,"(a)") "  2 Bounding box: User-defined custom box"
    end if
    write(*,"('    Box (Bohr): X[',f6.2,',',f6.2,'] Y[',f6.2,',',f6.2,'] Z[',f6.2,',',f6.2,']')") &
        bmin(1),bmax(1),bmin(2),bmax(2),bmin(3),bmax(3)
    if (igaugemode==1) then
        write(*,"(a)") "  3 Gauge-origin method: CSGT (CTOCD-DZ2, Becke weights)"
    else
        write(*,"(a)") "  3 Gauge-origin method: CTOCD-DZ1 (ipsocentric)"
    end if
    nact_mo=count(wfx_occ>1D-10)
    act_elec=sum(wfx_occ,mask=(wfx_occ>1D-10))
    write(c200tmp,"(f12.2)") act_elec
    if (nact_mo==count(wfx_occ0>1D-10)) then
        write(*,"(a,i0,a,a,' e)')") "  4 Orbital selection: All ",nact_mo," occupied MOs (",trim(adjustl(c200tmp))
    else
        write(*,"(a,i0,a,i0,a,a,' e)')") "  4 Orbital selection: ",nact_mo," of ",nwfx_mo," MOs active (",trim(adjustl(c200tmp))
    end if
    write(*,"('  5 Default magnetic field vector B: (',f7.3,',',f7.3,',',f7.3,')')") Bvec(1),Bvec(2),Bvec(3)
    write(*,"(a,a)") "  6 Default scalar function: ",trim(scalname(iscaltype))
    read(*,*) isel

    if (isel==-1) then
        exit
    else if (isel==1) then
        write(*,*) "1 Specify target total number of grid points (e.g. 60000, 100000, 200000)"
        write(*,*) "2 Specify uniform grid spacing in Bohr (e.g. 0.20)"
        read(*,*) isub
        if (isub==1) then
            igridmode=1
            write(*,*) "Input target number of grid points (recommended: 60000-200000):"
            read(*,*) ntargetpts
            ntargetpts=max(8000,ntargetpts)
        else if (isub==2) then
            igridmode=2
            write(*,*) "Input grid spacing in Bohr (e.g. 0.20):"
            read(*,*) gspac
            gspac=max(0.03D0,gspac)
        end if
    else if (isel==2) then
        write(*,*) "1 Molecular bounding box + extension distance (recommended)"
        write(*,*) "2 Custom box coordinates"
        read(*,*) isub
        if (isub==1) then
            iboxmode=1
            write(*,*) "Input extension distance beyond molecule in Bohr (e.g. 4.0):"
            read(*,*) molext
            molext=max(0.5D0,molext)
        else if (isub==2) then
            iboxmode=2
            write(*,*) "Input xmin,xmax,ymin,ymax,zmin,zmax in Bohr (prefix ""a"" for Angstrom, e.g. a-4,4,-4,4,-2,2):"
            read(*,"(a)") c200tmp
            c200tmp=adjustl(c200tmp)
            if (c200tmp(1:1)=='a'.or.c200tmp(1:1)=='A') then
                read(c200tmp(2:),*) cmin(1),cmax(1),cmin(2),cmax(2),cmin(3),cmax(3)
                cmin=cmin/b2a; cmax=cmax/b2a
            else
                read(c200tmp,*) cmin(1),cmax(1),cmin(2),cmax(2),cmin(3),cmax(3)
            end if
        end if
    else if (isel==3) then
        write(*,*) "1 CSGT (CTOCD-DZ2, Becke nuclear weights; exact match to Gaussian/classic AICD)"
        write(*,*) "2 CTOCD-DZ1 (ipsocentric, d(r) = r)"
        read(*,*) isub
        if (isub==1.or.isub==2) igaugemode=isub
    else if (isel==4) then
        call AICD_selorbs(nwfx_mo,wfx_occ0,wfx_occ,wfx_ene,wfx_motype)
    else if (isel==5) then
        call AICD_setBvec(natm_aicd,atmxyz,Bvec)
    else if (isel==6) then
        write(*,*) "Select default scalar function:"
        do i=1,5
            write(*,"(i2,' ',a)") i,trim(scalname(i))
        end do
        read(*,*) isub
        if (isub>=1.and.isub<=5) iscaltype=isub
    else if (isel==0) then
        nact_mo=count(wfx_occ>1D-10)
        if (nact_mo==0) then
            write(*,*) "Error: No active occupied orbitals selected! Please select orbitals via option 4."
            cycle
        end if
        if (allocated(Tgrid)) deallocate(Tgrid)
        allocate(Tgrid(9,gnx,gny,gnz))
        write(*,*)
        write(*,"(' Evaluating exact current density tensor on ',i4,' x',i4,' x',i4,' grid (',i9,' voxels, ',i5,' MOs)...')") &
            gnx,gny,gnz,gnx*gny*gnz,nact_mo
        call walltime(iwall1)
        call AICD_eval_wfx_grid(natm_aicd,atmxyz,nwfx_mo,nwfx_prim,wfx_pcen,wfx_ptyp,wfx_pexp, &
            wfx_occ,wfx_C7,igaugemode,gnx,gny,gnz,gorg,gd,Tgrid)
        call walltime(iwall2)
        write(*,"(' Calculation finished! Wall clock time:',i5,' s')") iwall2-iwall1

        do while(.true.)
            write(*,*)
            write(*,*) "================ AICD Post-Processing & Export ================"
            write(*,*) "-1 Exit AICD module"
            write(*,*) " 0 Return to parameter menu"
            write(*,*) " 1 Export .aicd file for interactive web viewer (viewer/AICD_viewer.html)"
            write(*,*) " 2 Export Gaussian .cub file of current scalar function"
            write(*,*) " 3 Visualize current scalar isosurface in Multiwfn GUI (and load into cubmat)"
            read(*,*) isub
            if (isub==-1) then
                goto 900
            else if (isub==0) then
                exit
            else if (isub==1) then
                outname=trim(basefile)//".aicd"
                write(*,"(a)") " Input output file path (press ENTER directly for """//trim(outname)//""")"
                read(*,"(a)") c200tmp
                if (len_trim(c200tmp)>0) outname=c200tmp
                call AICD_export_bin(outname,jobtitle,natm_aicd,atmZ,atmxyz,gnx,gny,gnz,gorg,gd,Bvec,def_isoval,def_olimit,iscaltype,Tgrid)
                write(*,"(a)") " Done! Exported """//trim(outname)//""""
                write(*,"(a)") " Open ""viewer/AICD_viewer.html"" in any web browser and load this file to plot the AICD map."
            else if (isub==2.or.isub==3) then
                nx=gnx; ny=gny; nz=gnz
                orgx=gorg(1); orgy=gorg(2); orgz=gorg(3)
                dx=gd(1); dy=gd(2); dz=gd(3)
                endx=orgx+(nx-1)*dx; endy=orgy+(ny-1)*dy; endz=orgz+(nz-1)*dz
                gridv1=(/ dx, 0D0, 0D0 /)
                gridv2=(/ 0D0, dy, 0D0 /)
                gridv3=(/ 0D0, 0D0, dz /)
                if (allocated(cubmat)) deallocate(cubmat)
                allocate(cubmat(nx,ny,nz))
                !$OMP PARALLEL DO PRIVATE(ix,iy,iz) NUM_THREADS(nthreads) COLLAPSE(2)
                do iz=1,nz
                    do iy=1,ny
                        do ix=1,nx
                            cubmat(ix,iy,iz)=AICD_evalscalar(Tgrid(:,ix,iy,iz),iscaltype,Bvec)
                        end do
                    end do
                end do
                !$OMP END PARALLEL DO
                ncenter_bak=ncenter
                if (allocated(a)) then
                    allocate(a_bak(ncenter))
                    a_bak=a
                    deallocate(a)
                end if
                ncenter=natm_aicd
                allocate(a(ncenter))
                do i=1,ncenter
                    a(i)%index=atmZ(i)
                    a(i)%name=ind2name(min(max(atmZ(i),0),nelesupp))
                    a(i)%x=atmxyz(1,i); a(i)%y=atmxyz(2,i); a(i)%z=atmxyz(3,i)
                    a(i)%charge=dble(atmZ(i))
                    a(i)%resid=1; a(i)%resname="UNK "
                end do
                if (isub==2) then
                    outname=trim(basefile)//"_AICD.cub"
                    write(*,"(a)") " Input cube file path (press ENTER directly for """//trim(outname)//""")"
                    read(*,"(a)") c200tmp
                    if (len_trim(c200tmp)>0) outname=c200tmp
                    open(10,file=outname,status="replace")
                    call outcube(cubmat,nx,ny,nz,orgx,orgy,orgz,gridv1,gridv2,gridv3,10)
                    close(10)
                    write(*,"(a)") " Cube file """//trim(outname)//""" has been exported."
                else
                    call drawisosurgui(1)
                end if
                if (ifiletype/=0.and.allocated(a_bak)) then
                    deallocate(a)
                    ncenter=ncenter_bak
                    allocate(a(ncenter))
                    a=a_bak
                end if
                if (allocated(a_bak)) deallocate(a_bak)
            end if
        end do
    end if
end do

900 continue
if (allocated(atmZ)) deallocate(atmZ)
if (allocated(atmxyz)) deallocate(atmxyz)
if (allocated(Tgrid)) deallocate(Tgrid)
if (allocated(wfx_pcen)) deallocate(wfx_pcen)
if (allocated(wfx_ptyp)) deallocate(wfx_ptyp)
if (allocated(wfx_motype)) deallocate(wfx_motype)
if (allocated(wfx_pexp)) deallocate(wfx_pexp)
if (allocated(wfx_occ0)) deallocate(wfx_occ0)
if (allocated(wfx_occ)) deallocate(wfx_occ)
if (allocated(wfx_ene)) deallocate(wfx_ene)
if (allocated(wfx_C7)) deallocate(wfx_C7)

contains

!!------- Generate Gaussian .gjf input file (nmr=csgt output=(wfx,csgt)) for AICD analysis
subroutine AICD_gengjf
character :: level*120,gjfname*200,wfxname*200,c200loc*200,bname*200
integer :: ichg,imult,ia

if (ncenter<=0.or..not.allocated(a)) then
    write(*,*) "Error: No molecular geometry is currently loaded in Multiwfn!"
    write(*,*) "Please boot Multiwfn with a structure/wavefunction file (e.g. .xyz/.gjf/.fch/.out) first."
    return
end if

call path2filename(filename,bname)
if (len_trim(bname)==0) bname="molecule"

write(*,*)
write(*,*) "Input theory level and basis set (press ENTER for ""b3lyp/6-31g(d)""):"
read(*,"(a)") level
if (len_trim(level)==0) level="b3lyp/6-31g(d)"

ichg=0; imult=1
if (loadcharge/=-99) ichg=loadcharge
if (loadmulti/=-99) imult=loadmulti
write(*,"(' Input net charge and spin multiplicity (press ENTER for ',i3,',',i3,'):')") ichg,imult
read(*,"(a)") c200loc
if (len_trim(c200loc)>0) read(c200loc,*) ichg,imult

gjfname=trim(bname)//"_AICD.gjf"
write(*,"(a)") " Input output .gjf filename (press ENTER for """//trim(gjfname)//"""):"
read(*,"(a)") c200loc
if (len_trim(c200loc)>0) gjfname=c200loc

wfxname=trim(bname)//"_csgt.wfx"
write(*,"(a)") " Input CSGT .wfx filename written by Gaussian (press ENTER for """//trim(wfxname)//"""):"
read(*,"(a)") c200loc
if (len_trim(c200loc)>0) wfxname=c200loc

open(10,file=gjfname,status="replace")
write(10,"(a)") "%nprocshared=8"
write(10,"(a)") "%mem=4GB"
write(10,"(a)") "#p "//trim(adjustl(level))//" nmr=csgt output=(wfx,csgt)"
write(10,"(a)") ""
write(10,"(a)") "AICD (CSGT .wfx) calculation generated by Multiwfn"
write(10,"(a)") ""
write(10,"(i4,i4)") ichg,imult
do ia=1,ncenter
    write(10,"(1x,a2,4x,3f14.8)") ind2name(min(max(a(ia)%index,0),nelesupp)),a(ia)%x*b2a,a(ia)%y*b2a,a(ia)%z*b2a
end do
write(10,"(a)") ""
write(10,"(a)") trim(adjustl(wfxname))
write(10,"(a)") ""
write(10,"(a)") ""
close(10)
write(*,"(a)") " Gaussian input file """//trim(gjfname)//""" has been generated!"
write(*,"(a)") " Run it with Gaussian (G09 / G16), then load """//trim(adjustl(wfxname))//""" here (or boot Multiwfn with it directly)."
end subroutine

!!------- Solve coupled CP-KS magnetic response directly from loaded AO wavefunction (.fch/.molden/.mwfn)
! Solves (A-B) U = b for the 6 purely imaginary CSGT perturbations (Lx,Ly,Lz,Dx,Dy,Dz) using batched
! antisymmetric exchange contractions from 1e2eint.f90 (exact for pure GGA, global/range-separated hybrids, and HF).
subroutine AICD_solve_cpks(jtitle,natm,aZ,axyz,nmo_w,nprim_w,pcen,ptyp,pexp,occ0,occ,ene,mtyp,C7,ok)
character(len=*),intent(out) :: jtitle
integer,intent(out) :: natm,nmo_w,nprim_w
integer,allocatable,intent(out) :: aZ(:),pcen(:),ptyp(:),mtyp(:)
real*8,allocatable,intent(out) :: axyz(:,:),pexp(:),occ0(:),occ(:),ene(:),C7(:,:,:)
logical,intent(out) :: ok

type(eri_env_t) :: env
character :: c200loc*200
integer :: ifunc,ierr_eri,nocc_a,nocc_b,nmo_a,nmo_b,nvirt_a,nvirt_b,ib_beg
integer :: ia,ip,im,k,nact_live,iw1,iw2
integer,allocatable :: vidx_a(:),vidx_b(:)
real*8 :: c_hf,c_lr,omega_rs
real*8,allocatable :: Cocc_a(:,:),Cvirt_a(:,:),eocc_a(:),evirt_a(:),Ua(:,:,:)
real*8,allocatable :: Cocc_b(:,:),Cvirt_b(:,:),eocc_b(:),evirt_b(:),Ub(:,:,:)
real*8,allocatable :: Cpert(:,:),Cprim(:,:)
logical :: need_eri

ok=.false.; jtitle="AICD"; natm=0; nmo_w=0; nprim_w=0

nmo_a=size(CObasa,2)
nocc_a=nint(naelec)
nocc_b=0; nmo_b=0; ib_beg=nmo_a+1
if (wfntype==1) then
    if (.not.allocated(CObasb)) then
        write(*,*) "Error: Unrestricted wavefunction is missing beta AO coefficients!"
        return
    end if
    nmo_b=size(CObasb,2)
    nocc_b=nint(nbelec)
    do k=1,nmo
        if (MOtype(k)==2) then
            ib_beg=k; exit
        end if
    end do
end if

!Collect non-zero virtual MOs (safely skips zero-padded columns from linear dependence)
allocate(vidx_a(max(1,nmo_a-nocc_a)))
nvirt_a=0
do k=nocc_a+1,nmo_a
    if (sum(CObasa(:,k)**2)>1D-10) then
        nvirt_a=nvirt_a+1
        vidx_a(nvirt_a)=k
    end if
end do
if (nocc_a<=0.or.nvirt_a<=0) then
    write(*,*) "Error: Virtual molecular orbitals are required for CP-KS but not found in this file!"
    deallocate(vidx_a)
    return
end if

nvirt_b=0
if (wfntype==1.and.nocc_b>0) then
    allocate(vidx_b(max(1,nmo_b-nocc_b)))
    do k=nocc_b+1,nmo_b
        if (sum(CObasb(:,k)**2)>1D-10) then
            nvirt_b=nvirt_b+1
            vidx_b(nvirt_b)=k
        end if
    end do
    if (nvirt_b<=0) then
        write(*,*) "Error: Beta virtual molecular orbitals are required for unrestricted CP-KS!"
        deallocate(vidx_a,vidx_b)
        return
    end if
end if

!Select exchange parameters of the functional used to generate the loaded wavefunction
write(*,*)
write(*,*) "Select the DFT functional / HF exchange parameters of the loaded wavefunction:"
write(*,*) " 0 Cancel and return"
write(*,*) " 1 Pure DFT (GGA/LDA, c_HF = 0; e.g. PBE, BLYP, BP86, TPSS, r2SCAN)"
write(*,*) " 2 B3LYP        (c_HF = 0.20)"
write(*,*) " 3 PBE0         (c_HF = 0.25)"
write(*,*) " 4 M06-2X       (c_HF = 0.54)"
write(*,*) " 5 BHandHLYP    (c_HF = 0.50)"
write(*,*) " 6 CAM-B3LYP    (c_HF = 0.19, c_LR = 0.46, omega = 0.33)"
write(*,*) " 7 wB97X/wB97XD (c_HF = 0.222036, c_LR = 0.777964, omega = 0.20)"
write(*,*) " 8 wB97X-D3     (c_HF = 0.195728, c_LR = 0.804272, omega = 0.25)"
write(*,*) " 9 Hartree-Fock (c_HF = 1.00)"
write(*,*) "10 Custom global or range-separated hybrid (c_HF, c_LR, omega)"
read(*,*) ifunc
if (ifunc==0) then
    deallocate(vidx_a)
    if (allocated(vidx_b)) deallocate(vidx_b)
    return
end if

c_hf=0D0; c_lr=0D0; omega_rs=0D0
select case (ifunc)
case (1)
    c_hf=0.0D0
case (2)
    c_hf=0.20D0
case (3)
    c_hf=0.25D0
case (4)
    c_hf=0.54D0
case (5)
    c_hf=0.50D0
case (6)
    c_hf=0.19D0; c_lr=0.46D0; omega_rs=0.33D0
case (7)
    c_hf=0.222036D0; c_lr=0.777964D0; omega_rs=0.20D0
case (8)
    c_hf=0.195728D0; c_lr=0.804272D0; omega_rs=0.25D0
case (9)
    c_hf=1.00D0
case (10)
    write(*,*) "Input exact exchange parameters: c_HF (for global hybrid, e.g. 0.25)"
    write(*,*) "or c_HF, c_LR, omega (for range-separated hybrid, e.g. 0.19, 0.46, 0.33):"
    read(*,"(a)") c200loc
    read(c200loc,*,iostat=ierr_eri) c_hf,c_lr,omega_rs
    if (ierr_eri/=0) then
        c_lr=0D0; omega_rs=0D0
        read(c200loc,*) c_hf
    end if
case default
    c_hf=0.20D0
end select

call walltime(iw1)
write(*,*)
write(*,"(a)") " Computing 1-electron angular momentum (r x grad) and velocity (grad) AO integrals..."
call genMagbas_curr
call genVelbas_curr

need_eri=(abs(c_hf)>1D-12 .or. (abs(c_lr)>1D-12 .and. omega_rs>1D-12))
if (need_eri) then
    write(*,"(a)") " Initializing 2-electron integral engine..."
    call eri_init(env,1.0e-14_dp,ierr_eri,show_prog_in=.true.)
    if (ierr_eri/=0) then
        write(*,"(' Error: Failed to initialize ERI engine (ierr =',i3,').')") ierr_eri
        deallocate(vidx_a)
        if (allocated(vidx_b)) deallocate(vidx_b)
        if (allocated(Magbas)) deallocate(Magbas)
        if (allocated(Velbas)) deallocate(Velbas)
        return
    end if
end if

!Solve Alpha spin channel (or closed-shell spin channel)
allocate(Cocc_a(nbasis,nocc_a),Cvirt_a(nbasis,nvirt_a),eocc_a(nocc_a),evirt_a(nvirt_a),Ua(nvirt_a,nocc_a,6))
Cocc_a=CObasa(:,1:nocc_a)
eocc_a=MOene(1:nocc_a)
do k=1,nvirt_a
    Cvirt_a(:,k)=CObasa(:,vidx_a(k))
    evirt_a(k)=MOene(vidx_a(k))
end do
if (wfntype==0) then
    call AICD_cpks_spin("Closed-shell",env,need_eri,c_hf,c_lr,omega_rs,nbasis,nocc_a,nvirt_a,Cocc_a,Cvirt_a,eocc_a,evirt_a,Ua)
else
    call AICD_cpks_spin("Alpha",env,need_eri,c_hf,c_lr,omega_rs,nbasis,nocc_a,nvirt_a,Cocc_a,Cvirt_a,eocc_a,evirt_a,Ua)
end if

!Solve Beta spin channel for unrestricted wavefunctions
if (wfntype==1.and.nocc_b>0) then
    allocate(Cocc_b(nbasis,nocc_b),Cvirt_b(nbasis,nvirt_b),eocc_b(nocc_b),evirt_b(nvirt_b),Ub(nvirt_b,nocc_b,6))
    Cocc_b=CObasb(:,1:nocc_b)
    eocc_b=MOene(ib_beg:ib_beg+nocc_b-1)
    do k=1,nvirt_b
        Cvirt_b(:,k)=CObasb(:,vidx_b(k))
        evirt_b(k)=MOene(ib_beg+vidx_b(k)-1)
    end do
    call AICD_cpks_spin("Beta",env,need_eri,c_hf,c_lr,omega_rs,nbasis,nocc_b,nvirt_b,Cocc_b,Cvirt_b,eocc_b,evirt_b,Ub)
end if

if (need_eri) call eri_free(env)
if (allocated(Magbas)) deallocate(Magbas)
if (allocated(Velbas)) deallocate(Velbas)

!Pack geometry, primitives, unperturbed MOs, and 6 perturbed MOs into unified C7(7,nprims,nmo_w)
natm=ncenter
nprim_w=nprims
nmo_w=nocc_a+nocc_b
allocate(aZ(natm),axyz(3,natm),pcen(nprim_w),ptyp(nprim_w),pexp(nprim_w))
allocate(occ0(nmo_w),occ(nmo_w),ene(nmo_w),mtyp(nmo_w),C7(7,nprim_w,nmo_w))
do ia=1,natm
    aZ(ia)=a(ia)%index
    axyz(1,ia)=a(ia)%x; axyz(2,ia)=a(ia)%y; axyz(3,ia)=a(ia)%z
end do
do ip=1,nprim_w
    pcen(ip)=b(ip)%center
    ptyp(ip)=b(ip)%type
    pexp(ip)=b(ip)%exp
end do

!Convert Alpha (or closed-shell) occupied and perturbed AO MOs to primitive basis
allocate(Cpert(nbasis,nocc_a),Cprim(nprim_w,nocc_a))
call AICD_aobas2prim(nocc_a,Cocc_a,Cprim)
C7(1,:,1:nocc_a)=Cprim
do im=1,6
    call dgemm('N','N',nbasis,nocc_a,nvirt_a,1.0D0,Cvirt_a,nbasis,Ua(:,:,im),nvirt_a,0.0D0,Cpert,nbasis)
    call AICD_aobas2prim(nocc_a,Cpert,Cprim)
    C7(1+im,:,1:nocc_a)=Cprim
end do
deallocate(Cpert,Cprim)

if (wfntype==0) then
    occ0(1:nocc_a)=2D0
    mtyp(1:nocc_a)=0
    ene(1:nocc_a)=eocc_a
    occ(1:nocc_a)=MOocc(1:nocc_a)
else
    occ0(1:nocc_a)=1D0
    mtyp(1:nocc_a)=1
    ene(1:nocc_a)=eocc_a
    occ(1:nocc_a)=MOocc(1:nocc_a)
    if (nocc_b>0) then
        allocate(Cpert(nbasis,nocc_b),Cprim(nprim_w,nocc_b))
        call AICD_aobas2prim(nocc_b,Cocc_b,Cprim)
        C7(1,:,nocc_a+1:nmo_w)=Cprim
        do im=1,6
            call dgemm('N','N',nbasis,nocc_b,nvirt_b,1.0D0,Cvirt_b,nbasis,Ub(:,:,im),nvirt_b,0.0D0,Cpert,nbasis)
            call AICD_aobas2prim(nocc_b,Cpert,Cprim)
            C7(1+im,:,nocc_a+1:nmo_w)=Cprim
        end do
        deallocate(Cpert,Cprim)
        occ0(nocc_a+1:nmo_w)=1D0
        mtyp(nocc_a+1:nmo_w)=2
        ene(nocc_a+1:nmo_w)=eocc_b
        occ(nocc_a+1:nmo_w)=MOocc(ib_beg:ib_beg+nocc_b-1)
    end if
end if

deallocate(vidx_a,Cocc_a,Cvirt_a,eocc_a,evirt_a,Ua)
if (allocated(vidx_b)) deallocate(vidx_b)
if (allocated(Cocc_b)) deallocate(Cocc_b,Cvirt_b,eocc_b,evirt_b,Ub)

call path2filename(filename,c200loc)
if (len_trim(c200loc)>0) jtitle=c200loc(1:min(80,len_trim(c200loc)))
call walltime(iw2)
nact_live=count(occ>1D-10)
if (nact_live/=count(occ0>1D-10)) then
    write(*,"(' Using current orbital occupations from Multiwfn (',i5,' of ',i5,' MOs active).')") nact_live,nmo_w
end if
write(*,"(' CP-KS magnetic response ready (',i5,' atoms, ',i5,' occupied MOs, ',i6,' primitives, wall time:',i4,' s).')") &
    natm,nmo_w,nprim_w,iw2-iw1
ok=.true.
end subroutine

!!------- Solve batched CP-KS linear system (A-B) U = b for 6 imaginary perturbations via Preconditioned CG
! Perturbations 1..3: +<a|(r x grad)_beta|i>; perturbations 4..6: -<a|grad_gamma|i>.
subroutine AICD_cpks_spin(spinlab,env,need_eri,c_hf,c_lr,omega_rs,nbas,nocc,nvirt,Cocc,Cvirt,eocc,evirt,Uout)
character(len=*),intent(in) :: spinlab
type(eri_env_t),intent(in) :: env
logical,intent(in) :: need_eri
real*8,intent(in) :: c_hf,c_lr,omega_rs
integer,intent(in) :: nbas,nocc,nvirt
real*8,intent(in) :: Cocc(nbas,nocc),Cvirt(nbas,nvirt),eocc(nocc),evirt(nvirt)
real*8,intent(out) :: Uout(nvirt,nocc,6)

integer,parameter :: maxiter=40
real*8,parameter :: rtol=1.0D-6
integer :: m,k,ia,ii,iter,nrun,act_id(6)
real*8 :: bnorm(6),rho_old(6),rho_new,denom,alp,bet,rmax,rglob
logical :: done(6)
real*8,allocatable :: invgap(:,:),gap(:,:),rhs(:,:,:),res(:,:,:),zmat(:,:,:),pmat(:,:,:),qmat(:,:,:)
real*8,allocatable :: tmp(:,:),D_arr(:,:,:),K_arr(:,:,:),K_lr(:,:,:)

allocate(invgap(nvirt,nocc),gap(nvirt,nocc),rhs(nvirt,nocc,6))

!Build orbital energy gap matrix and diagonal preconditioner
do ii=1,nocc
    do ia=1,nvirt
        gap(ia,ii)=evirt(ia)-eocc(ii)
        invgap(ia,ii)=1.0D0/max(gap(ia,ii),1.0D-4)
    end do
end do

!Build MO-basis RHS matrices: +Magorb (1..3) and -Velorb (4..6)
allocate(tmp(nbas,nocc))
do m=1,3
    call dgemm('N','N',nbas,nocc,nbas, 1.0D0,Magbas(m,:,:),nbas,Cocc,nbas,0.0D0,tmp,nbas)
    call dgemm('T','N',nvirt,nocc,nbas,1.0D0,Cvirt,nbas,tmp,nbas,0.0D0,rhs(:,:,m),nvirt)
    call dgemm('N','N',nbas,nocc,nbas,-1.0D0,Velbas(m,:,:),nbas,Cocc,nbas,0.0D0,tmp,nbas)
    call dgemm('T','N',nvirt,nocc,nbas,1.0D0,Cvirt,nbas,tmp,nbas,0.0D0,rhs(:,:,3+m),nvirt)
end do
deallocate(tmp)

!Uncoupled initial guess U_ai = b_ai / (e_a - e_i); exact immediately for pure DFT (c_HF = c_LR = 0)
do m=1,6
    Uout(:,:,m)=rhs(:,:,m)*invgap
    bnorm(m)=maxval(abs(rhs(:,:,m)))
end do
if (.not.need_eri) then
    write(*,"(a)") " CP-KS ("//trim(spinlab)//"): pure DFT (uncoupled = exact, 0 ERI iterations)."
    deallocate(invgap,gap,rhs)
    return
end if

done=(bnorm<1.0D-12)
nrun=0
do m=1,6
    if (.not.done(m)) then
        nrun=nrun+1; act_id(nrun)=m
    end if
end do
if (nrun==0) then
    deallocate(invgap,gap,rhs)
    return
end if

allocate(res(nvirt,nocc,6),zmat(nvirt,nocc,6),pmat(nvirt,nocc,6),qmat(nvirt,nocc,6))
allocate(D_arr(nbas,nbas,6),K_arr(nbas,nbas,6),tmp(nbas,nocc))
if (abs(c_lr)>1D-12.and.omega_rs>1D-12) then
    allocate(K_lr(nbas,nbas,6))
else
    allocate(K_lr(1,1,1))
end if

!Initial matrix-vector product (A-B)[U0] for all non-trivial perturbations
write(*,"(' Solving coupled CP-KS equations (',a,', ',i1,' active perturbations)...')") trim(spinlab),nrun
write(*,"('   CP-KS iter  0 (initial residual, active =',i2,'):')") nrun
call AICD_cpks_apply_AB(env,c_hf,c_lr,omega_rs,nbas,nocc,nvirt,Cocc,Cvirt,gap,nrun,act_id,Uout,qmat,tmp,D_arr,K_arr,K_lr)
res=0D0; zmat=0D0; pmat=0D0; rho_old=0D0; rglob=0D0
do k=1,nrun
    m=act_id(k)
    res(:,:,m)=rhs(:,:,m)-qmat(:,:,m)
    rmax=maxval(abs(res(:,:,m)))
    if (rmax>rglob) rglob=rmax
    if (rmax<=max(1.0D-7,rtol*bnorm(m))) then
        done(m)=.true.
    else
        zmat(:,:,m)=res(:,:,m)*invgap
        pmat(:,:,m)=zmat(:,:,m)
        rho_old(m)=sum(res(:,:,m)*zmat(:,:,m))
    end if
end do
write(*,"('   -> initial max residual =',es10.2)") rglob

!Batched Preconditioned Conjugate Gradient iterations
do iter=1,maxiter
    nrun=0
    do m=1,6
        if (.not.done(m)) then
            nrun=nrun+1; act_id(nrun)=m
        end if
    end do
    if (nrun==0) exit

    write(*,"('   CP-KS iter ',i2,' (active =',i2,'):')") iter,nrun
    call AICD_cpks_apply_AB(env,c_hf,c_lr,omega_rs,nbas,nocc,nvirt,Cocc,Cvirt,gap,nrun,act_id,pmat,qmat,tmp,D_arr,K_arr,K_lr)
    rglob=0D0
    do k=1,nrun
        m=act_id(k)
        denom=sum(pmat(:,:,m)*qmat(:,:,m))
        if (denom<=1.0D-30) then
            done(m)=.true.
            cycle
        end if
        alp=rho_old(m)/denom
        Uout(:,:,m)=Uout(:,:,m)+alp*pmat(:,:,m)
        res(:,:,m)=res(:,:,m)-alp*qmat(:,:,m)
        rmax=maxval(abs(res(:,:,m)))
        if (rmax>rglob) rglob=rmax
        if (rmax<=max(1.0D-7,rtol*bnorm(m))) then
            done(m)=.true.
        else
            zmat(:,:,m)=res(:,:,m)*invgap
            rho_new=sum(res(:,:,m)*zmat(:,:,m))
            bet=rho_new/rho_old(m)
            pmat(:,:,m)=zmat(:,:,m)+bet*pmat(:,:,m)
            rho_old(m)=rho_new
        end if
    end do
    write(*,"('   -> max residual =',es10.2)") rglob
end do

write(*,"(' CP-KS (',a,'): converged in ',i2,' PCG iterations (max residual: ',es9.2,').')") &
    trim(spinlab),min(iter-1,maxiter),rglob

deallocate(invgap,gap,rhs,res,zmat,pmat,qmat,D_arr,K_arr,K_lr,tmp)
end subroutine

!!------- Apply (A-B) magnetic response operator to a batch of nr MO-response matrices via 1e2eint.f90
subroutine AICD_cpks_apply_AB(env,c_hf,c_lr,omega_rs,nbas,nocc,nvirt,Cocc,Cvirt,gap,nr,ids,Xin,Yout,tmp,D_arr,K_arr,K_lr)
type(eri_env_t),intent(in) :: env
real*8,intent(in) :: c_hf,c_lr,omega_rs
integer,intent(in) :: nbas,nocc,nvirt,nr,ids(6)
real*8,intent(in) :: Cocc(nbas,nocc),Cvirt(nbas,nvirt),gap(nvirt,nocc),Xin(nvirt,nocc,6)
real*8,intent(inout) :: Yout(nvirt,nocc,6),tmp(nbas,nocc),D_arr(nbas,nbas,6),K_arr(nbas,nbas,6),K_lr(:,:,:)
integer :: kk,mm
real*8 :: dnorm,eri_thr

do kk=1,nr
    mm=ids(kk)
    call dgemm('N','N',nbas,nocc,nvirt,1.0D0,Cvirt,nbas,Xin(:,:,mm),nvirt,0.0D0,tmp,nbas)
    call dgemm('N','T',nbas,nbas,nocc, 1.0D0,tmp,nbas,Cocc,nbas,0.0D0,D_arr(:,:,kk),nbas)
    D_arr(:,:,kk)=D_arr(:,:,kk)-transpose(D_arr(:,:,kk))
end do

dnorm=max(1.0D-12,maxval(abs(D_arr(:,:,1:nr))))
eri_thr=1.0D-10*dnorm
K_arr(:,:,1:nr)=0D0
if (abs(c_hf)>1D-12) then
    call eri_build_K_batch(env,nr,D_arr(:,:,1:nr),K_arr(:,:,1:nr),eri_thr,show_prog_in=.true.)
    if (abs(c_hf-1.0D0)>1D-12) K_arr(:,:,1:nr)=c_hf*K_arr(:,:,1:nr)
end if
if (abs(c_lr)>1D-12.and.omega_rs>1D-12) then
    call eri_build_K_batch(env,nr,D_arr(:,:,1:nr),K_lr(:,:,1:nr),eri_thr,omega_rs,RS_LR,show_prog_in=.true.)
    K_arr(:,:,1:nr)=K_arr(:,:,1:nr)+c_lr*K_lr(:,:,1:nr)
end if

do kk=1,nr
    mm=ids(kk)
    call dgemm('N','N',nbas,nocc,nbas, 1.0D0,K_arr(:,:,kk),nbas,Cocc,nbas,0.0D0,tmp,nbas)
    call dgemm('T','N',nvirt,nocc,nbas,-1.0D0,Cvirt,nbas,tmp,nbas,0.0D0,Yout(:,:,mm),nvirt)
    Yout(:,:,mm)=Yout(:,:,mm)+gap*Xin(:,:,mm)
end do
end subroutine

!!------- Convert nvec AO-basis orbital coefficient vectors (spherical or Cartesian) to primitive GTF basis
! Mirrors sub.f90 CObas2CO without modifying global CO array.
subroutine AICD_aobas2prim(nvec,C_ao,C_prim)
integer,intent(in) :: nvec
real*8,intent(in) :: C_ao(nbasis,nvec)
real*8,intent(out) :: C_prim(nprims,nvec)

integer :: iprog,nbas_car,ipos5,ipos6,ish,isht,n5,n6,imo,ibas,iGTF
real*8 :: conv5d6d(6,5),conv7f10f(10,7),conv9g15g(15,9),conv11h21h(21,11)
real*8,allocatable :: C_car(:,:)

iprog=1
if (ifiletype==9) iprog=2
call gensphcartab(iprog,conv5d6d,conv7f10f,conv9g15g,conv11h21h)

nbas_car=sum(shtype2nbas(abs(shtype(:))))
allocate(C_car(nbas_car,nvec))
C_car=0D0

ipos5=1; ipos6=1
do ish=1,nshell
    isht=shtype(ish)
    n5=shtype2nbas(isht)
    n6=shtype2nbas(abs(isht))
    if (isht>=0) then
        C_car(ipos6:ipos6+n6-1,:)=C_ao(ipos5:ipos5+n5-1,:)
    else if (isht==-2) then
        C_car(ipos6:ipos6+n6-1,:)=matmul(conv5d6d,C_ao(ipos5:ipos5+n5-1,:))
    else if (isht==-3) then
        C_car(ipos6:ipos6+n6-1,:)=matmul(conv7f10f,C_ao(ipos5:ipos5+n5-1,:))
    else if (isht==-4) then
        C_car(ipos6:ipos6+n6-1,:)=matmul(conv9g15g,C_ao(ipos5:ipos5+n5-1,:))
    else if (isht==-5) then
        C_car(ipos6:ipos6+n6-1,:)=matmul(conv11h21h,C_ao(ipos5:ipos5+n5-1,:))
    end if
    ipos5=ipos5+n5
    ipos6=ipos6+n6
end do

do imo=1,nvec
    do ibas=1,nbas_car
        do iGTF=primstart(ibas),primend(ibas)
            C_prim(iGTF,imo)=C_car(ibas,imo)*primconnorm(iGTF)
        end do
    end do
end do
deallocate(C_car)
end subroutine

!!------- Parse Gaussian CSGT .wfx file (geometry, primitives, unperturbed MOs, and 6 perturbed MO sets)
! Inherits live Multiwfn MOocc when loading the file booted at startup (preserving main function 22 / 6->26 edits).
subroutine AICD_loadwfx(wfile,isboot,jtitle,natm,aZ,axyz,nmo_w,nprim_w,pcen,ptyp,pexp,occ0,occ,ene,mtyp,C7,ok)
character(len=*),intent(in) :: wfile
logical,intent(in) :: isboot
character(len=*),intent(out) :: jtitle
integer,intent(out) :: natm,nmo_w,nprim_w
integer,allocatable,intent(out) :: aZ(:),pcen(:),ptyp(:),mtyp(:)
real*8,allocatable,intent(out) :: axyz(:,:),pexp(:),occ0(:),occ(:),ene(:),C7(:,:,:)
logical,intent(out) :: ok

integer,parameter :: convGseq(35)=(/ (0,ib=1,20), 35,25,21,34,33, 29,24,26,22,32, 30,23,31,28,27 /)
character(len=74),parameter :: ptags(6)=(/ &
    "<Molecular Orbital Primitive Coefficients, Lx Perturbed, CSGT, First-Order", &
    "<Molecular Orbital Primitive Coefficients, Ly Perturbed, CSGT, First-Order", &
    "<Molecular Orbital Primitive Coefficients, Lz Perturbed, CSGT, First-Order", &
    "<Molecular Orbital Primitive Coefficients, Dx Perturbed, CSGT, First-Order", &
    "<Molecular Orbital Primitive Coefficients, Dy Perturbed, CSGT, First-Order", &
    "<Molecular Orbital Primitive Coefficients, Dz Perturbed, CSGT, First-Order" /)
character :: spintype*30,line*200,c200loc*200
integer :: ios,ifnd,npert,ia,imo,ip,ib,nhigh,nact_live
real*8,allocatable :: ctmp(:)

ok=.false.; jtitle="AICD"; natm=0; nmo_w=0; nprim_w=0

open(10,file=wfile,status="old",iostat=ios)
if (ios/=0) then
    write(*,*) "Error: Unable to open "//trim(wfile)
    return
end if

call loclabel(10,"<Number of Perturbations>",ifnd)
npert=0
if (ifnd==1) then
    read(10,*)
    read(10,*,iostat=ios) npert
end if
call loclabel(10,trim(ptags(1)),ifnd)
if (ifnd==0.or.npert<6) then
    close(10)
    write(*,*) "Error: This .wfx file does not contain CSGT first-order perturbed orbitals!"
    write(*,*) "Please run Gaussian with: nmr=csgt output=(wfx,csgt)"
    return
end if

call loclabel(10,"<Title>",ifnd)
if (ifnd==1) then
    read(10,*)
    read(10,"(a)",iostat=ios) line
    line=adjustl(line)
    if (len_trim(line)>0.and.line(1:1)/='<') jtitle=line(1:min(80,len_trim(line)))
end if
if (trim(jtitle)=="AICD") then
    call path2filename(wfile,c200loc)
    if (len_trim(c200loc)>0) jtitle=c200loc(1:min(80,len_trim(c200loc)))
end if

call loclabel(10,"<Number of Nuclei>",ifnd)
read(10,*); read(10,*) natm
call loclabel(10,"<Number of Occupied Molecular Orbitals>",ifnd)
read(10,*); read(10,*) nmo_w
call loclabel(10,"<Number of Primitives>",ifnd)
read(10,*); read(10,*) nprim_w

allocate(aZ(natm),axyz(3,natm),pcen(nprim_w),ptyp(nprim_w),pexp(nprim_w))
allocate(occ0(nmo_w),occ(nmo_w),ene(nmo_w),mtyp(nmo_w),C7(7,nprim_w,nmo_w),ctmp(nprim_w))

call loclabel(10,"<Atomic Numbers>",ifnd)
read(10,*); read(10,*) aZ
call loclabel(10,"<Nuclear Cartesian Coordinates>",ifnd)
read(10,*)
do ia=1,natm
    read(10,*) axyz(1,ia),axyz(2,ia),axyz(3,ia)
end do
call loclabel(10,"<Primitive Centers>",ifnd)
read(10,*); read(10,*) pcen
call loclabel(10,"<Primitive Types>",ifnd)
read(10,*); read(10,*) ptyp
nhigh=0
do ip=1,nprim_w
    if (ptyp(ip)>=21.and.ptyp(ip)<=35) then
        ptyp(ip)=convGseq(ptyp(ip))
    else if (ptyp(ip)>56) then
        nhigh=nhigh+1
    end if
end do
call loclabel(10,"<Primitive Exponents>",ifnd)
read(10,*); read(10,*) pexp
call loclabel(10,"<Molecular Orbital Occupation Numbers>",ifnd)
read(10,*); read(10,*) occ0
call loclabel(10,"<Molecular Orbital Energies>",ifnd)
read(10,*); read(10,*) ene
call loclabel(10,"<Molecular Orbital Spin Types>",ifnd)
mtyp=0
if (ifnd==1) then
    read(10,*)
    do imo=1,nmo_w
        read(10,"(a)") spintype
        spintype=adjustl(spintype)
        if (spintype=="Alpha and Beta") then
            mtyp(imo)=0
        else if (spintype=="Alpha") then
            mtyp(imo)=1
        else if (spintype=="Beta") then
            mtyp(imo)=2
        end if
    end do
end if

!Read unperturbed MO primitive coefficients
call loclabel(10,"<Molecular Orbital Primitive Coefficients>",ifnd)
if (ifnd==0) then
    close(10); deallocate(ctmp)
    write(*,*) "Error: Missing unperturbed MO coefficients in .wfx file!"
    return
end if
read(10,*)
do imo=1,nmo_w
    read(10,*); read(10,*); read(10,*)
    read(10,*) ctmp
    C7(1,:,imo)=ctmp
end do

!Read 6 CSGT first-order perturbed MO primitive coefficient blocks (Lx,Ly,Lz,Dx,Dy,Dz)
do ib=1,6
    call loclabel(10,trim(ptags(ib)),ifnd,0)
    if (ifnd==0) call loclabel(10,trim(ptags(ib)),ifnd,1)
    if (ifnd==0) then
        close(10); deallocate(ctmp)
        write(*,"(a)") " Error: Missing block "//trim(ptags(ib))//"> in .wfx file!"
        return
    end if
    read(10,*)
    do imo=1,nmo_w
        read(10,*); read(10,*); read(10,*)
        read(10,*) ctmp
        C7(1+ib,:,imo)=ctmp
    end do
end do
close(10)
deallocate(ctmp)

if (nhigh>0) then
    write(*,"(a,i5,a)") " Warning:",nhigh," primitives exceed h-type angular momentum and will be ignored."
    do ip=1,nprim_w
        if (ptyp(ip)>56) then
            ptyp(ip)=1
            C7(:,ip,:)=0D0
        end if
    end do
end if

!Inherit live Multiwfn MOocc if loading the booted .wfx file (preserves main function 22 / 6->26 edits)
occ=occ0
if (isboot.and.trim(adjustl(wfile))==trim(adjustl(filename)).and.allocated(MOocc)) then
    if (size(MOocc)==nmo_w) then
        occ=MOocc
        nact_live=count(occ>1D-10)
        if (nact_live/=count(occ0>1D-10)) then
            write(*,"(' Using current orbital occupations from Multiwfn (',i5,' of ',i5,' MOs active).')") &
                nact_live,nmo_w
        end if
    end if
end if

write(*,"(' Loaded CSGT .wfx: ',i5,' atoms, ',i5,' occupied MOs, ',i6,' primitives (6 perturbations).')") &
    natm,nmo_w,nprim_w
ok=.true.
end subroutine

!!------- Interactive orbital selector for .wfx mode (all MOs, custom index/range, MO list, Alpha/Beta spin)
subroutine AICD_selorbs(nmo_w,occ0,occ,ene,mtyp)
integer,intent(in) :: nmo_w,mtyp(nmo_w)
real*8,intent(in) :: occ0(nmo_w),ene(nmo_w)
real*8,intent(inout) :: occ(nmo_w)
character :: c1000*1000,spinlab*5
integer :: isel_o,ntmp,im
integer,allocatable :: iarr(:)
logical :: is_unrest

is_unrest=any(mtyp==1).or.any(mtyp==2)
do while(.true.)
    write(*,*)
    write(*,"(' Currently active MOs:',i5,' /',i5,'   (electrons:',f8.2,')')") &
        count(occ>1D-10),nmo_w,sum(occ,mask=(occ>1D-10))
    write(*,*) "-1 Return"
    write(*,*) " 0 Include all occupied MOs (reset to original .wfx occupations)"
    write(*,*) " 1 Select specific orbital indices/ranges (e.g. 17,20-21)"
    write(*,*) " 2 List all MOs (index, energy, occupation, spin)"
    if (is_unrest) then
        write(*,*) " 3 Select Alpha MOs only"
        write(*,*) " 4 Select Beta MOs only"
    end if
    read(*,*) isel_o
    if (isel_o==-1) then
        exit
    else if (isel_o==0) then
        occ=occ0
    else if (isel_o==1) then
        write(*,*) "Input orbital indices/ranges (e.g. 17,20-21 or 1-16,18-19):"
        read(*,"(a)") c1000
        call str2arr(c1000,ntmp)
        if (ntmp<=0) then
            write(*,*) "Error: Invalid orbital range!"
            cycle
        end if
        allocate(iarr(ntmp))
        call str2arr(c1000,ntmp,iarr)
        if (any(iarr<1).or.any(iarr>nmo_w)) then
            write(*,"(' Error: Orbital index must be between 1 and ',i5)") nmo_w
            deallocate(iarr)
            cycle
        end if
        occ=0D0
        do im=1,ntmp
            if (occ0(iarr(im))>1D-10) then
                occ(iarr(im))=occ0(iarr(im))
            else
                occ(iarr(im))=1D0
            end if
        end do
        deallocate(iarr)
    else if (isel_o==2) then
        write(*,*) "   MO     Energy (a.u.)    Orig.Occ   Active.Occ   Spin"
        do im=1,nmo_w
            if (mtyp(im)==0) then
                spinlab="A+B  "
            else if (mtyp(im)==1) then
                spinlab="Alpha"
            else
                spinlab="Beta "
            end if
            write(*,"(i5,f17.6,f11.4,f13.4,4x,a)") im,ene(im),occ0(im),occ(im),trim(spinlab)
        end do
    else if (is_unrest.and.isel_o==3) then
        occ=0D0
        where (mtyp==1) occ=occ0
    else if (is_unrest.and.isel_o==4) then
        occ=0D0
        where (mtyp==2) occ=occ0
    end if
end do
end subroutine

!!------- Analytically evaluate 3D current density tensor grid T(9,nx,ny,nz) from CSGT .wfx orbitals
! igmode=1: CSGT / CTOCD-DZ2 (unadjusted Becke weights via sub.f90); igmode=2: CTOCD-DZ1 (ipsocentric, d=r).
subroutine AICD_eval_wfx_grid(natm,axyz,nmo_w,nprim_w,pcen,ptyp,pexp,occ,C7,igmode,nxo,nyo,nzo,ogo,gdo,Tout)
integer,intent(in) :: natm,nmo_w,nprim_w,pcen(nprim_w),ptyp(nprim_w),igmode,nxo,nyo,nzo
real*8,intent(in) :: axyz(3,natm),pexp(nprim_w),occ(nmo_w),C7(7,nprim_w,nmo_w),ogo(3),gdo(3)
real(real32),intent(out) :: Tout(9,nxo,nyo,nzo)

integer :: nact,imo,ia,ip,ix,iy,iz,k,np_act,j,ib,lx,ly,lz,nbak,ndone_g,ntot_g,last_pg,ipg
integer,allocatable :: px_l(:),py_l(:),pz_l(:),pidx(:)
real*8,allocatable :: invRij(:,:),aij(:,:),wact(:),Cact(:,:,:)
real*8,allocatable :: dr_atm(:,:),r2_atm(:),pval(:),pgx(:),pgy(:),pgz(:),Pval_b(:)
real*8 :: rad_unif(0:nelesupp)
real*8 :: px,py,pz,dx,dy,dz,a_exp,twoa,expt,fx,fy,fz,dfx,dfy,dfz,tmp
real*8 :: p0,g0x,g0y,g0z,pL(3),gLx(3),gLy(3),gLz(3),pD(3),gDx(3),gDy(3),gDz(3)
real*8 :: c0,cL,cD,pv,gx,gy,gz,w,rho,Jp(3,3),Kp(3,3),dvec(3),u(3),Tloc(9)
type(atomtype),allocatable :: abak(:)

!Pack active MOs into contiguous array
nact=count(occ>1D-10)
allocate(wact(nact),Cact(7,nprim_w,nact),px_l(nprim_w),py_l(nprim_w),pz_l(nprim_w))
j=0
do imo=1,nmo_w
    if (occ(imo)>1D-10) then
        j=j+1
        wact(j)=occ(imo)
        Cact(:,:,j)=C7(:,:,imo)
    end if
end do
do ip=1,nprim_w
    px_l(ip)=type2ix(ptyp(ip))
    py_l(ip)=type2iy(ptyp(ip))
    pz_l(ip)=type2iz(ptyp(ip))
end do

!Reuse sub.f90 Becke engine (genBecke_precomp + BeckePvec_pre) with uniform radii (aij=0, exact Gaussian CSGT)
allocate(invRij(natm,natm),aij(natm,natm))
invRij=0D0; aij=0D0
nbak=ncenter
if (igmode==1) then
    if (allocated(a)) then
        allocate(abak(ncenter)); abak=a; deallocate(a)
    end if
    ncenter=natm
    allocate(a(natm))
    do ia=1,natm
        a(ia)%index=1
        a(ia)%x=axyz(1,ia); a(ia)%y=axyz(2,ia); a(ia)%z=axyz(3,ia)
    end do
    rad_unif=1D0
    call genBecke_precomp(rad_unif,invRij,aij)
end if

ndone_g=0; ntot_g=max(1,nyo*nzo); last_pg=0
call showprog(0,100)

!$OMP PARALLEL DEFAULT(SHARED) NUM_THREADS(nthreads) &
!$OMP PRIVATE(iz,iy,ix,ia,ip,k,j,ib,np_act,lx,ly,lz,px,py,pz,dx,dy,dz,a_exp,twoa,expt, &
!$OMP   fx,fy,fz,dfx,dfy,dfz,tmp,p0,g0x,g0y,g0z,pL,gLx,gLy,gLz,pD,gDx,gDy,gDz, &
!$OMP   c0,cL,cD,pv,gx,gy,gz,w,rho,Jp,Kp,dvec,u,Tloc,ipg, &
!$OMP   dr_atm,r2_atm,pval,pgx,pgy,pgz,pidx,Pval_b)
allocate(dr_atm(3,natm),r2_atm(natm),pval(nprim_w),pgx(nprim_w),pgy(nprim_w),pgz(nprim_w), &
    pidx(nprim_w),Pval_b(natm))

!$OMP DO COLLAPSE(2) SCHEDULE(DYNAMIC,4)
do iz=1,nzo
    do iy=1,nyo
        pz=ogo(3)+dble(iz-1)*gdo(3)
        py=ogo(2)+dble(iy-1)*gdo(2)
        do ix=1,nxo
            px=ogo(1)+dble(ix-1)*gdo(1)
            do ia=1,natm
                dx=px-axyz(1,ia); dy=py-axyz(2,ia); dz=pz-axyz(3,ia)
                dr_atm(1,ia)=dx; dr_atm(2,ia)=dy; dr_atm(3,ia)=dz
                r2_atm(ia)=dx*dx+dy*dy+dz*dz
            end do

            !Evaluate active primitives and gradients (cutoff exp(-36) ~ 2e-16)
            np_act=0
            do ip=1,nprim_w
                ia=pcen(ip)
                a_exp=pexp(ip)
                tmp=-a_exp*r2_atm(ia)
                if (tmp<-36.0D0) cycle
                expt=exp(tmp)
                dx=dr_atm(1,ia); dy=dr_atm(2,ia); dz=dr_atm(3,ia)
                lx=px_l(ip); ly=py_l(ip); lz=pz_l(ip)
                if (lx==0) then
                    fx=1D0; dfx=0D0
                else if (lx==1) then
                    fx=dx; dfx=1D0
                else if (lx==2) then
                    fx=dx*dx; dfx=2D0*dx
                else
                    tmp=dx**(lx-1); fx=tmp*dx; dfx=dble(lx)*tmp
                end if
                if (ly==0) then
                    fy=1D0; dfy=0D0
                else if (ly==1) then
                    fy=dy; dfy=1D0
                else if (ly==2) then
                    fy=dy*dy; dfy=2D0*dy
                else
                    tmp=dy**(ly-1); fy=tmp*dy; dfy=dble(ly)*tmp
                end if
                if (lz==0) then
                    fz=1D0; dfz=0D0
                else if (lz==1) then
                    fz=dz; dfz=1D0
                else if (lz==2) then
                    fz=dz*dz; dfz=2D0*dz
                else
                    tmp=dz**(lz-1); fz=tmp*dz; dfz=dble(lz)*tmp
                end if
                twoa=2D0*a_exp
                np_act=np_act+1
                pidx(np_act)=ip
                pval(np_act)=fx*fy*fz*expt
                pgx(np_act)=(dfx-twoa*dx*fx)*fy*fz*expt
                pgy(np_act)=fx*(dfy-twoa*dy*fy)*fz*expt
                pgz(np_act)=fx*fy*(dfz-twoa*dz*fz)*expt
            end do

            if (np_act==0) then
                Tout(:,ix,iy,iz)=0.0_real32
                cycle
            end if

            !Accumulate orbital contributions to density, Jp (L-perturbed), and Kp (D-perturbed)
            rho=0D0; Jp=0D0; Kp=0D0
            do j=1,nact
                p0=0D0; g0x=0D0; g0y=0D0; g0z=0D0
                pL=0D0; gLx=0D0; gLy=0D0; gLz=0D0
                pD=0D0; gDx=0D0; gDy=0D0; gDz=0D0
                do k=1,np_act
                    ip=pidx(k)
                    pv=pval(k); gx=pgx(k); gy=pgy(k); gz=pgz(k)
                    c0=Cact(1,ip,j)
                    p0=p0+c0*pv; g0x=g0x+c0*gx; g0y=g0y+c0*gy; g0z=g0z+c0*gz
                    do ib=1,3
                        cL=Cact(1+ib,ip,j)
                        pL(ib)=pL(ib)+cL*pv
                        gLx(ib)=gLx(ib)+cL*gx; gLy(ib)=gLy(ib)+cL*gy; gLz(ib)=gLz(ib)+cL*gz
                        cD=Cact(4+ib,ip,j)
                        pD(ib)=pD(ib)+cD*pv
                        gDx(ib)=gDx(ib)+cD*gx; gDy(ib)=gDy(ib)+cD*gy; gDz(ib)=gDz(ib)+cD*gz
                    end do
                end do
                w=wact(j)
                rho=rho+w*p0*p0
                do ib=1,3
                    Jp(1,ib)=Jp(1,ib)+w*(pL(ib)*g0x-p0*gLx(ib))
                    Jp(2,ib)=Jp(2,ib)+w*(pL(ib)*g0y-p0*gLy(ib))
                    Jp(3,ib)=Jp(3,ib)+w*(pL(ib)*g0z-p0*gLz(ib))
                    Kp(1,ib)=Kp(1,ib)+w*(pD(ib)*g0x-p0*gDx(ib))
                    Kp(2,ib)=Kp(2,ib)+w*(pD(ib)*g0y-p0*gDy(ib))
                    Kp(3,ib)=Kp(3,ib)+w*(pD(ib)*g0z-p0*gDz(ib))
                end do
            end do

            !Gauge-origin shift d(r): CSGT (Becke weights via sub.f90) or CTOCD-DZ1 (ipsocentric d=r)
            if (igmode==1) then
                call BeckePvec_pre(px,py,pz,Pval_b,3,invRij,aij)
                dvec=0D0
                do ia=1,natm
                    if (Pval_b(ia)>0D0) dvec=dvec+Pval_b(ia)*axyz(:,ia)
                end do
                u=(/ px-dvec(1), py-dvec(2), pz-dvec(3) /)
            else
                dvec=(/ px, py, pz /)
                u=0D0
            end if

            !Assemble column-major current density tensor T(:,beta) = J^{B_beta}
            do ib=1,3
                Tloc(ib)  =0.5D0*(Jp(ib,1)+dvec(2)*Kp(ib,3)-dvec(3)*Kp(ib,2))
                Tloc(3+ib)=0.5D0*(Jp(ib,2)+dvec(3)*Kp(ib,1)-dvec(1)*Kp(ib,3))
                Tloc(6+ib)=0.5D0*(Jp(ib,3)+dvec(1)*Kp(ib,2)-dvec(2)*Kp(ib,1))
            end do
            if (igmode==1) then
                Tloc(2)=Tloc(2)+0.5D0*rho*u(3); Tloc(3)=Tloc(3)-0.5D0*rho*u(2)
                Tloc(4)=Tloc(4)-0.5D0*rho*u(3); Tloc(6)=Tloc(6)+0.5D0*rho*u(1)
                Tloc(7)=Tloc(7)+0.5D0*rho*u(2); Tloc(8)=Tloc(8)-0.5D0*rho*u(1)
            end if
            Tout(:,ix,iy,iz)=real(Tloc,real32)
        end do
        !$OMP CRITICAL (aicd_grid_prog)
        ndone_g=ndone_g+1
        ipg=(100*ndone_g)/ntot_g
        if (ipg>last_pg) then
            last_pg=ipg
            call showprog(ipg,100)
        end if
        !$OMP END CRITICAL (aicd_grid_prog)
    end do
end do
!$OMP END DO

deallocate(dr_atm,r2_atm,pval,pgx,pgy,pgz,pidx,Pval_b)
!$OMP END PARALLEL
if (last_pg<100) call showprog(100,100)

if (igmode==1) then
    deallocate(a)
    ncenter=nbak
    if (allocated(abak)) then
        allocate(a(ncenter)); a=abak; deallocate(abak)
    end if
end if
deallocate(wact,Cact,px_l,py_l,pz_l,invRij,aij)
end subroutine

!!------- Set default magnetic field unit vector B directly or perpendicular to a least-squares atomic plane
subroutine AICD_setBvec(natm,xyz_in,Bout)
integer,intent(in) :: natm
real*8,intent(in) :: xyz_in(3,natm)
real*8,intent(inout) :: Bout(3)
character :: c1000*1000
integer :: isel_b,ntmp,nbak,ia
integer,allocatable :: iarr(:)
real*8 :: vn,xn,yn,zn,rn,rmsf
type(atomtype),allocatable :: abak(:)

write(*,*) "1 Input vector components directly (e.g. 0,0,1)"
write(*,*) "2 Set B perpendicular to the plane fitted by >=3 atoms (e.g. ring atoms)"
read(*,*) isel_b
if (isel_b==1) then
    write(*,*) "Input Bx, By, Bz (will be normalized automatically):"
    read(*,*) Bout(1),Bout(2),Bout(3)
    vn=sqrt(sum(Bout**2))
    if (vn>1D-12) then
        Bout=Bout/vn
    else
        Bout=(/ 0D0, 0D0, 1D0 /)
    end if
else if (isel_b==2) then
    write(*,*) "Input indices of at least 3 atoms (e.g. 1-6 or 1,2,3,4,5,6):"
    read(*,"(a)") c1000
    call str2arr(c1000,ntmp)
    if (ntmp<3) then
        write(*,*) "Error: At least 3 atoms are required!"
        return
    end if
    allocate(iarr(ntmp))
    call str2arr(c1000,ntmp,iarr)
    if (any(iarr<1).or.any(iarr>natm)) then
        write(*,*) "Error: Atom index out of range!"
        deallocate(iarr)
        return
    end if
    nbak=ncenter
    if (allocated(a)) then
        allocate(abak(ncenter)); abak=a; deallocate(a)
    end if
    ncenter=natm; allocate(a(natm))
    do ia=1,natm
        a(ia)%x=xyz_in(1,ia); a(ia)%y=xyz_in(2,ia); a(ia)%z=xyz_in(3,ia)
    end do
    call ptsfitplane(iarr,ntmp,xn,yn,zn,rn,rmsf)
    deallocate(a); ncenter=nbak
    if (allocated(abak)) then
        allocate(a(ncenter)); a=abak; deallocate(abak)
    end if
    deallocate(iarr)
    vn=sqrt(xn**2+yn**2+zn**2)
    if (vn>1D-12) Bout=(/ xn/vn, yn/vn, zn/vn /)
    write(*,"(' Plane RMS error:',f9.5,' Angstrom; B = (',3f8.4,')')") rmsf*b2a,Bout
end if
end subroutine

!!------- Evaluate scalar invariant or |J(B)| from a 9-element column-major current density tensor
! itype=1: ACID (symmetric anisotropy), =2: full anisotropy, =3: antisymmetric, =4: isotropy, =5: |J(B)|.
pure real*8 function AICD_evalscalar(t9,itype,Bv)
real(real32),intent(in) :: t9(9)
integer,intent(in) :: itype
real*8,intent(in) :: Bv(3)
real*8 :: txx,tyx,tzx,txy,tyy,tzy,txz,tyz,tzz,d0,d1,d2,s0,s1,s2,jx,jy,jz

txx=dble(t9(1)); tyx=dble(t9(2)); tzx=dble(t9(3))
txy=dble(t9(4)); tyy=dble(t9(5)); tzy=dble(t9(6))
txz=dble(t9(7)); tyz=dble(t9(8)); tzz=dble(t9(9))

if (itype==1) then !Standard ACID (symmetric anisotropy, matching AICD matrix.inl)
    d0=txx-tyy; d1=tyy-tzz; d2=tzz-txx
    s0=txy+tyx; s1=txz+tzx; s2=tyz+tzy
    AICD_evalscalar=sqrt(0.5D0*(d0*d0+d1*d1+d2*d2) + 0.75D0*(s0*s0+s1*s1+s2*s2))
else if (itype==2) then !Full anisotropy
    d0=txx-tyy; d1=tyy-tzz; d2=tzz-txx
    AICD_evalscalar=sqrt(abs(0.5D0*(d0*d0+d1*d1+d2*d2) + 3.0D0*(txy*tyx+tyz*tzy+txz*tzx)))
else if (itype==3) then !Antisymmetric anisotropy
    AICD_evalscalar=sqrt(0.75D0*((txy-tyx)**2 + (tyz-tzy)**2 + (txz-tzx)**2))
else if (itype==4) then !Isotropy
    AICD_evalscalar=abs((txx+tyy+tzz)/3.0D0)
else !|J| for magnetic field vector B
    jx=txx*Bv(1)+txy*Bv(2)+txz*Bv(3)
    jy=tyx*Bv(1)+tyy*Bv(2)+tyz*Bv(3)
    jz=tzx*Bv(1)+tzy*Bv(2)+tzz*Bv(3)
    AICD_evalscalar=sqrt(jx*jx+jy*jy+jz*jz)
end if
end function

!!------- Compute regular 3D Cartesian grid dimensions, origin, and spacings from bounding box
! imode=1: fit to target total grid points ntgt; imode=2: use explicit uniform spacing gsp (Bohr).
subroutine AICD_calcgrid(imode,ntgt,gsp,bmn,bmx,nxo,nyo,nzo,ogo,gdo)
integer,intent(in) :: imode,ntgt
real*8,intent(in) :: gsp,bmn(3),bmx(3)
integer,intent(out) :: nxo,nyo,nzo
real*8,intent(out) :: ogo(3),gdo(3)
real*8 :: blen(3),ppu

blen=max(0.5D0,bmx-bmn)
if (imode==1) then
    ppu=(dble(ntgt)/(blen(1)*blen(2)*blen(3)))**(1D0/3D0)
    nxo=max(8,nint(blen(1)*ppu))
    nyo=max(8,nint(blen(2)*ppu))
    nzo=max(8,nint(blen(3)*ppu))
else
    nxo=max(8,ceiling(blen(1)/gsp)+1)
    nyo=max(8,ceiling(blen(2)/gsp)+1)
    nzo=max(8,ceiling(blen(3)/gsp)+1)
end if
ogo=bmn
gdo(1)=blen(1)/dble(nxo-1)
gdo(2)=blen(2)/dble(nyo-1)
gdo(3)=blen(3)/dble(nzo-1)
end subroutine

!!------- Export binary .aicd (MWAICD01) file for interactive WebGL2 visualization (viewer/AICD_viewer.html)
subroutine AICD_export_bin(ofname,jtitle,natm,aZ,axyz,nxo,nyo,nzo,ogo,gdo,Bv,diso,olimit,itype,Tout)
character(len=*),intent(in) :: ofname,jtitle
integer,intent(in) :: natm,aZ(natm),nxo,nyo,nzo,itype
real*8,intent(in) :: axyz(3,natm),ogo(3),gdo(3),Bv(3),diso,olimit
real(real32),intent(in) :: Tout(9,nxo,nyo,nzo)

character(len=8),parameter :: magic="MWAICD01"
character(len=80) :: title80
integer(int32) :: hdr_i(4),scal_i,ia
integer(int32),allocatable :: Z32(:)
real(real32) :: hdr_g(6),hdr_p(5)
real(real32),allocatable :: xyz32(:,:)

title80=jtitle
hdr_i=(/ int(natm,int32), int(nxo,int32), int(nyo,int32), int(nzo,int32) /)
hdr_g=(/ real(ogo(1),real32), real(ogo(2),real32), real(ogo(3),real32), &
         real(gdo(1),real32), real(gdo(2),real32), real(gdo(3),real32) /)
hdr_p=(/ real(Bv(1),real32), real(Bv(2),real32), real(Bv(3),real32), &
         real(diso,real32), real(olimit,real32) /)
scal_i=int(itype,int32)
allocate(Z32(natm),xyz32(3,natm))
do ia=1,natm
    Z32(ia)=int(aZ(ia),int32)
    xyz32(:,ia)=real(axyz(:,ia),real32)
end do

open(10,file=ofname,access="stream",form="unformatted",status="replace")
write(10) magic
write(10) hdr_i
write(10) hdr_g
write(10) hdr_p
write(10) scal_i
write(10) title80
write(10) Z32
write(10) xyz32
write(10) Tout
close(10)

deallocate(Z32,xyz32)
end subroutine

end subroutine
