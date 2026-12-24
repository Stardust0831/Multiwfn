!!------------------- Mouse rotate module. Used to rotate, roll, zoom, and pan system in GUI by dragging mouse
!Link user32.lib
!Written by Yujie Liu, 2025-04-08 (http://bbs.keinsci.com/thread-52873-1-1.html)
!Modified and greatly extended by Tian Lu, 2025-4-28 (http://bbs.keinsci.com/thread-53146-1-1.html)
!Extended with Win32 DrawWidget subclassing for GaussView-style right-button roll/zoom & free 3D trackball rotation
!Ref.: https://learn.microsoft.com/en-us/windows/win32/inputdev/wm-lbuttondown
#ifndef disable_mouse_rotate
#ifdef _WIN32
	!Use Intel Fortran IFWIN
#	ifdef __INTEL_COMPILER
		module mouse_rotate_mod
		use IFWIN
		implicit none
		private
		public :: bind_mouse_rotate, mouse_rotate

		integer(HANDLE) :: h_subclassed = 0
		integer(LONG_PTR) :: orig_wndproc = 0
		integer :: drag_btn = 0          ! 0=none, 1=left, 2=right
		integer :: startX = 0, startY = 0
		logical :: isCtrlPressed = .false.
		logical :: isShiftPressed = .false.
		logical :: isDrawing = .false.

		contains

			pure integer function get_x_lparam(lp)
				integer(LONG_PTR), intent(in) :: lp
				integer :: v
				v = int(IAND(lp, int(Z'FFFF', LONG_PTR)))
				if (v >= 32768) v = v - 65536
				get_x_lparam = v
			end function get_x_lparam

			pure integer function get_y_lparam(lp)
				integer(LONG_PTR), intent(in) :: lp
				integer :: v
				v = int(IAND(ISHFT(lp, -16), int(Z'FFFF', LONG_PTR)))
				if (v >= 32768) v = v - 65536
				get_y_lparam = v
			end function get_y_lparam

			subroutine redraw_after_mouse()
				use defvar
				use plot
				character tmpstr*20
				if (isDrawing) return
				isDrawing = .true.
				if (GUI_mode /= 2) then
					call drawmol
				else if (GUI_mode == 2) then
					call drawplane(dp_init1,dp_end1,dp_init2,dp_end2,dp_init3,dp_end3)
					write(tmpstr,"(f8.2)") XVU
					call SWGTXT(idissetplaneXVU,tmpstr)
					write(tmpstr,"(f8.2)") YVU
					call SWGTXT(idissetplaneYVU,tmpstr)
				end if
				isDrawing = .false.
			end subroutine redraw_after_mouse

			integer(LRESULT) function draw_wndproc(hwnd, umsg, wp, lp)
				!DEC$ ATTRIBUTES STDCALL :: draw_wndproc
				use defvar
				use plot
				integer(HANDLE), value :: hwnd
				integer(UINT), value :: umsg
				integer(UINT_PTR), value :: wp
				integer(LONG_PTR), value :: lp
				integer :: currentX, currentY, delx, dely
				real*8 :: ZVUtmp, XFACtmp
				integer(HANDLE) :: dummy_h
				integer(BOOL) :: dummy_b
				integer(LONG_PTR) :: prev_proc

				select case (umsg)
				case (WM_LBUTTONDOWN)
					if (drag_btn == 0) then
						startX = get_x_lparam(lp)
						startY = get_y_lparam(lp)
						isCtrlPressed = (IAND(wp, int(MK_CONTROL, UINT_PTR)) /= 0)
						isShiftPressed = (IAND(wp, int(MK_SHIFT, UINT_PTR)) /= 0)
						drag_btn = 1
						dummy_h = SetFocus(hwnd)
						dummy_h = SetCapture(hwnd)
					end if
					draw_wndproc = 0
					return

				case (WM_RBUTTONDOWN)
					if (drag_btn == 0) then
						startX = get_x_lparam(lp)
						startY = get_y_lparam(lp)
						isCtrlPressed = .false.
						isShiftPressed = .false.
						drag_btn = 2
						dummy_h = SetFocus(hwnd)
						dummy_h = SetCapture(hwnd)
					end if
					draw_wndproc = 0
					return

				case (WM_MOUSEMOVE)
					if (drag_btn /= 0 .and. .not. isDrawing) then
						currentX = get_x_lparam(lp)
						currentY = get_y_lparam(lp)
						delx = currentX - startX
						dely = currentY - startY

						if (abs(delx) > 2 .or. abs(dely) > 2) then
							startX = currentX
							startY = currentY

							if (drag_btn == 2 .or. (drag_btn == 1 .and. isCtrlPressed)) then
								!Zoom in/out (drag up = zoom in, drag down = zoom out)
								if (iorthoview == 0) then
									ZVUtmp = ZVU + dble(dely) * 0.01D0
									if (ZVUtmp > 2D0) ZVU = ZVUtmp
								else
									XFACtmp = XFAC - dble(dely) * 0.002D0
									if (XFACtmp > 0.05D0) XFAC = XFACtmp
								end if
								!Rotate along screen (GaussView style: drag right = clockwise)
								camrotang = camrotang - dble(delx) * 0.2D0
							else if (drag_btn == 1 .and. isShiftPressed) then
								ORIGIN_3D_X = ORIGIN_3D_X + delx * 2
								ORIGIN_3D_Y = ORIGIN_3D_Y + dely * 2
							else if (drag_btn == 1) then !Free 3D trackball rotation
								call rotate_view_screen(XVU,YVU,camrotang,dble(delx)*0.3D0,dble(dely)*0.3D0,0D0)
							end if
							call redraw_after_mouse()
						end if
						draw_wndproc = 0
						return
					end if

				case (WM_LBUTTONUP)
					if (drag_btn == 1) then
						drag_btn = 0
						dummy_b = ReleaseCapture()
					end if
					draw_wndproc = 0
					return

				case (WM_RBUTTONUP)
					if (drag_btn == 2) then
						drag_btn = 0
						dummy_b = ReleaseCapture()
					end if
					draw_wndproc = 0
					return

				case (WM_CAPTURECHANGED, WM_CANCELMODE)
					drag_btn = 0

				case (WM_NCDESTROY)
					prev_proc = orig_wndproc
					orig_wndproc = 0
					h_subclassed = 0
					drag_btn = 0
					isDrawing = .false.
					if (prev_proc /= 0) then
						dummy_h = SetWindowLongPtr(hwnd, GWLP_WNDPROC, prev_proc)
						draw_wndproc = CallWindowProc(prev_proc, hwnd, umsg, wp, lp)
					else
						draw_wndproc = DefWindowProc(hwnd, umsg, wp, lp)
					end if
					return
				end select

				if (orig_wndproc /= 0) then
					draw_wndproc = CallWindowProc(orig_wndproc, hwnd, umsg, wp, lp)
				else
					draw_wndproc = DefWindowProc(hwnd, umsg, wp, lp)
				end if
			end function draw_wndproc

			subroutine bind_mouse_rotate(id)
				use dislin
				integer, intent(in) :: id
				integer :: xid
				integer(HANDLE) :: h_draw

				call gwgxid(id, xid)
				h_draw = int(IAND(int(xid, 8), 4294967295_8), HANDLE)
				if (h_draw == NULL) return
				if (IsWindow(h_draw) == 0) return
				if (h_draw == h_subclassed .and. orig_wndproc /= 0) return

				drag_btn = 0
				isDrawing = .false.
				orig_wndproc = SetWindowLongPtr(h_draw, GWLP_WNDPROC, LOC(draw_wndproc))
				if (orig_wndproc /= 0) h_subclassed = h_draw
			end subroutine bind_mouse_rotate

			subroutine mouse_rotate(id)
				integer, intent(in) :: id
				call bind_mouse_rotate(id)
			end subroutine mouse_rotate
		end module mouse_rotate_mod

#	else !Use general C binding (Win64)
		module mouse_rotate_mod
			use, intrinsic :: iso_c_binding
			implicit none
			private
			public :: bind_mouse_rotate, mouse_rotate

			integer(c_int), parameter :: GWLP_WNDPROC      = -4
			integer(c_int), parameter :: WM_NCDESTROY      = 130   !0x0082
			integer(c_int), parameter :: WM_CANCELMODE     = 31    !0x001F
			integer(c_int), parameter :: WM_MOUSEMOVE      = 512   !0x0200
			integer(c_int), parameter :: WM_LBUTTONDOWN    = 513   !0x0201
			integer(c_int), parameter :: WM_LBUTTONUP      = 514   !0x0202
			integer(c_int), parameter :: WM_RBUTTONDOWN    = 516   !0x0204
			integer(c_int), parameter :: WM_RBUTTONUP      = 517   !0x0205
			integer(c_int), parameter :: WM_CAPTURECHANGED = 533   !0x0215
			integer(c_intptr_t), parameter :: MK_SHIFT     = 4_c_intptr_t
			integer(c_intptr_t), parameter :: MK_CONTROL   = 8_c_intptr_t

			integer(c_intptr_t) :: h_subclassed = 0
			type(c_funptr) :: orig_wndproc = c_null_funptr
			integer :: drag_btn = 0
			integer :: startX = 0, startY = 0
			logical :: isCtrlPressed = .false.
			logical :: isShiftPressed = .false.
			logical :: isDrawing = .false.

			interface
				function SetCapture(hWnd) bind(c, name='SetCapture')
					import :: c_intptr_t
					integer(c_intptr_t) :: SetCapture
					integer(c_intptr_t), value :: hWnd
				end function

				function ReleaseCapture() bind(c, name='ReleaseCapture')
					import :: c_int
					integer(c_int) :: ReleaseCapture
				end function

				function SetFocus(hWnd) bind(c, name='SetFocus')
					import :: c_intptr_t
					integer(c_intptr_t) :: SetFocus
					integer(c_intptr_t), value :: hWnd
				end function

				function IsWindow(hWnd) bind(c, name='IsWindow')
					import :: c_int, c_intptr_t
					integer(c_int) :: IsWindow
					integer(c_intptr_t), value :: hWnd
				end function

				function SetWindowLongPtrA(hWnd, nIndex, dwNewLong) bind(c, name='SetWindowLongPtrA')
					import :: c_int, c_intptr_t, c_funptr
					type(c_funptr) :: SetWindowLongPtrA
					integer(c_intptr_t), value :: hWnd
					integer(c_int), value :: nIndex
					type(c_funptr), value :: dwNewLong
				end function

				function CallWindowProcA(lpPrevWndFunc, hWnd, Msg, wParam, lParam) bind(c, name='CallWindowProcA')
					import :: c_int, c_intptr_t, c_funptr
					integer(c_intptr_t) :: CallWindowProcA
					type(c_funptr), value :: lpPrevWndFunc
					integer(c_intptr_t), value :: hWnd
					integer(c_int), value :: Msg
					integer(c_intptr_t), value :: wParam, lParam
				end function

				function DefWindowProcA(hWnd, Msg, wParam, lParam) bind(c, name='DefWindowProcA')
					import :: c_int, c_intptr_t
					integer(c_intptr_t) :: DefWindowProcA
					integer(c_intptr_t), value :: hWnd
					integer(c_int), value :: Msg
					integer(c_intptr_t), value :: wParam, lParam
				end function
			end interface

		contains

			pure integer function get_x_lparam(lp)
				integer(c_intptr_t), intent(in) :: lp
				integer :: v
				v = int(iand(lp, 65535_c_intptr_t))
				if (v >= 32768) v = v - 65536
				get_x_lparam = v
			end function get_x_lparam

			pure integer function get_y_lparam(lp)
				integer(c_intptr_t), intent(in) :: lp
				integer :: v
				v = int(iand(ishft(lp, -16), 65535_c_intptr_t))
				if (v >= 32768) v = v - 65536
				get_y_lparam = v
			end function get_y_lparam

			subroutine redraw_after_mouse()
				use defvar
				use plot
				character tmpstr*20
				if (isDrawing) return
				isDrawing = .true.
				if (GUI_mode /= 2) then
					call drawmol
				else if (GUI_mode == 2) then
					call drawplane(dp_init1,dp_end1,dp_init2,dp_end2,dp_init3,dp_end3)
					write(tmpstr,"(f8.2)") XVU
					call SWGTXT(idissetplaneXVU,tmpstr)
					write(tmpstr,"(f8.2)") YVU
					call SWGTXT(idissetplaneYVU,tmpstr)
				end if
				isDrawing = .false.
			end subroutine redraw_after_mouse

			function draw_wndproc(hwnd, umsg, wp, lp) result(res) bind(c)
				use defvar
				use plot
				integer(c_intptr_t), value :: hwnd, wp, lp
				integer(c_int), value :: umsg
				integer(c_intptr_t) :: res
				integer :: currentX, currentY, delx, dely
				real*8 :: ZVUtmp, XFACtmp
				integer(c_intptr_t) :: dummy_h
				integer(c_int) :: dummy_i
				type(c_funptr) :: prev_proc, dummy_fp

				select case (umsg)
				case (WM_LBUTTONDOWN)
					if (drag_btn == 0) then
						startX = get_x_lparam(lp)
						startY = get_y_lparam(lp)
						isCtrlPressed = (iand(wp, MK_CONTROL) /= 0)
						isShiftPressed = (iand(wp, MK_SHIFT) /= 0)
						drag_btn = 1
						dummy_h = SetFocus(hwnd)
						dummy_h = SetCapture(hwnd)
					end if
					res = 0
					return

				case (WM_RBUTTONDOWN)
					if (drag_btn == 0) then
						startX = get_x_lparam(lp)
						startY = get_y_lparam(lp)
						isCtrlPressed = .false.
						isShiftPressed = .false.
						drag_btn = 2
						dummy_h = SetFocus(hwnd)
						dummy_h = SetCapture(hwnd)
					end if
					res = 0
					return

				case (WM_MOUSEMOVE)
					if (drag_btn /= 0 .and. .not. isDrawing) then
						currentX = get_x_lparam(lp)
						currentY = get_y_lparam(lp)
						delx = currentX - startX
						dely = currentY - startY

						if (abs(delx) > 2 .or. abs(dely) > 2) then
							startX = currentX
							startY = currentY

							if (drag_btn == 2 .or. (drag_btn == 1 .and. isCtrlPressed)) then
								!Zoom in/out (drag up = zoom in, drag down = zoom out)
								if (iorthoview == 0) then
									ZVUtmp = ZVU + dble(dely) * 0.01D0
									if (ZVUtmp > 2D0) ZVU = ZVUtmp
								else
									XFACtmp = XFAC - dble(dely) * 0.002D0
									if (XFACtmp > 0.05D0) XFAC = XFACtmp
								end if
								!Rotate along screen (GaussView style: drag right = clockwise)
								camrotang = camrotang - dble(delx) * 0.2D0
							else if (drag_btn == 1 .and. isShiftPressed) then
								ORIGIN_3D_X = ORIGIN_3D_X + delx * 2
								ORIGIN_3D_Y = ORIGIN_3D_Y + dely * 2
							else if (drag_btn == 1) then
								call rotate_view_screen(XVU,YVU,camrotang,dble(delx)*0.3D0,dble(dely)*0.3D0,0D0)
							end if
							call redraw_after_mouse()
						end if
						res = 0
						return
					end if

				case (WM_LBUTTONUP)
					if (drag_btn == 1) then
						drag_btn = 0
						dummy_i = ReleaseCapture()
					end if
					res = 0
					return

				case (WM_RBUTTONUP)
					if (drag_btn == 2) then
						drag_btn = 0
						dummy_i = ReleaseCapture()
					end if
					res = 0
					return

				case (WM_CAPTURECHANGED, WM_CANCELMODE)
					drag_btn = 0

				case (WM_NCDESTROY)
					prev_proc = orig_wndproc
					orig_wndproc = c_null_funptr
					h_subclassed = 0
					drag_btn = 0
					isDrawing = .false.
					if (c_associated(prev_proc)) then
						dummy_fp = SetWindowLongPtrA(hwnd, GWLP_WNDPROC, prev_proc)
						res = CallWindowProcA(prev_proc, hwnd, umsg, wp, lp)
					else
						res = DefWindowProcA(hwnd, umsg, wp, lp)
					end if
					return
				end select

				if (c_associated(orig_wndproc)) then
					res = CallWindowProcA(orig_wndproc, hwnd, umsg, wp, lp)
				else
					res = DefWindowProcA(hwnd, umsg, wp, lp)
				end if
			end function draw_wndproc

			subroutine bind_mouse_rotate(id)
				use dislin
				integer, intent(in) :: id
				integer :: xid
				integer(c_intptr_t) :: h_draw

				call gwgxid(id, xid)
				h_draw = iand(int(xid, c_intptr_t), 4294967295_c_intptr_t)
				if (h_draw == 0) return
				if (IsWindow(h_draw) == 0) return
				if (h_draw == h_subclassed .and. c_associated(orig_wndproc)) return

				drag_btn = 0
				isDrawing = .false.
				orig_wndproc = SetWindowLongPtrA(h_draw, GWLP_WNDPROC, c_funloc(draw_wndproc))
				if (c_associated(orig_wndproc)) h_subclassed = h_draw
			end subroutine bind_mouse_rotate

			subroutine mouse_rotate(id)
				integer, intent(in) :: id
				call bind_mouse_rotate(id)
			end subroutine mouse_rotate
		end module mouse_rotate_mod
#	endif
#else
	! Use X11/Xt directly on DISLIN's OpenMotif DrawingArea widget (no prior click needed; supports Left & Right drag)
	module mouse_rotate_mod
		use, intrinsic :: iso_c_binding
		use xlib
		implicit none
		private
		public :: bind_mouse_rotate, mouse_rotate, wrap_XtCreateManagedWidget, wrap_qqwini

		integer(c_int), parameter :: XC_exchange    = 50        ! exchange cursor shape
		integer(c_int), parameter :: ShiftMask      = 1
		integer(c_int), parameter :: ControlMask    = 4

		! Exact C Xlib XButtonEvent / XMotionEvent layouts (using integer(c_int) for C Bool)
		type, bind(c) :: c_xbutton_event
			integer(c_int)  :: type
			integer(c_long) :: serial
			integer(c_int)  :: send_event
			type(c_ptr)     :: display
			integer(c_long) :: window
			integer(c_long) :: root
			integer(c_long) :: subwindow
			integer(c_long) :: time
			integer(c_int)  :: x
			integer(c_int)  :: y
			integer(c_int)  :: x_root
			integer(c_int)  :: y_root
			integer(c_int)  :: state
			integer(c_int)  :: button
			integer(c_int)  :: same_screen
		end type c_xbutton_event

		type, bind(c) :: c_xmotion_event
			integer(c_int)    :: type
			integer(c_long)   :: serial
			integer(c_int)    :: send_event
			type(c_ptr)       :: display
			integer(c_long)   :: window
			integer(c_long)   :: root
			integer(c_long)   :: subwindow
			integer(c_long)   :: time
			integer(c_int)    :: x
			integer(c_int)    :: y
			integer(c_int)    :: x_root
			integer(c_int)    :: y_root
			integer(c_int)    :: state
			character(c_char) :: is_hint
			integer(c_int)    :: same_screen
		end type c_xmotion_event

		type(c_ptr) :: last_draw_widget = c_null_ptr
		integer(c_int) :: cached_screen_bpp = 0_c_int
		integer :: drag_btn = 0          ! 0=none, 1=left, 3=right
		integer(c_int) :: startx = 0, starty = 0
		logical :: isCtrlPressed = .false.
		logical :: isShiftPressed = .false.
		logical :: isDrawing = .false.
		integer(c_long) :: drag_cursor = 0

		interface
			function real_XtCreateManagedWidget(name, widget_class, parent, args, num_args) &
				result(w) bind(c, name="__real_XtCreateManagedWidget")
				import :: c_ptr, c_int
				type(c_ptr), value :: name, widget_class, parent, args
				integer(c_int), value :: num_args
				type(c_ptr) :: w
			end function real_XtCreateManagedWidget

			subroutine real_qqwini(ctx, dev, p3, p4, p5, p6, p7, p8, p9, &
				out_bpp, p11, p12, p13, p14, p15) bind(c, name="__real_qqwini")
				import :: c_ptr, c_int
				type(c_ptr), value :: ctx
				integer(c_int), value :: dev
				type(c_ptr), value :: p3, p4, p5, p6, p7, p8, p9, out_bpp
				type(c_ptr), value :: p11, p12, p13, p14, p15
			end subroutine real_qqwini

			subroutine XtAddEventHandler(w, event_mask, nonmaskable, proc, client_data) &
				bind(c, name="XtAddEventHandler")
				import :: c_ptr, c_long, c_signed_char, c_funptr
				type(c_ptr), value :: w
				integer(c_long), value :: event_mask
				integer(c_signed_char), value :: nonmaskable
				type(c_funptr), value :: proc
				type(c_ptr), value :: client_data
			end subroutine XtAddEventHandler

			function XCheckTypedWindowEvent(display, window, event_type, event_return) &
				result(found) bind(c, name="XCheckTypedWindowEvent")
				import :: c_ptr, c_long, c_int
				type(c_ptr), value :: display, event_return
				integer(c_long), value :: window
				integer(c_int), value :: event_type
				integer(c_int) :: found
			end function XCheckTypedWindowEvent

			function XCreateFontCursor(display, shape) bind(c, name="XCreateFontCursor")
				import :: c_int, c_ptr, c_long
				type(c_ptr), value :: display
				integer(c_int), value :: shape
				integer(c_long) :: XCreateFontCursor
			end function XCreateFontCursor

			subroutine XDefineCursor(display, window, cursor) bind(c, name="XDefineCursor")
				import :: c_ptr, c_long
				type(c_ptr), value :: display
				integer(c_long), value :: window, cursor
			end subroutine XDefineCursor

			subroutine XUndefineCursor(display, window) bind(c, name="XUndefineCursor")
				import :: c_ptr, c_long
				type(c_ptr), value :: display
				integer(c_long), value :: window
			end subroutine XUndefineCursor

			subroutine XFreeCursor(display, cursor) bind(c, name="XFreeCursor")
				import :: c_ptr, c_long
				type(c_ptr), value :: display
				integer(c_long), value :: cursor
			end subroutine XFreeCursor
		end interface

	contains

		logical function is_drawing_area_name(name_ptr)
			type(c_ptr), intent(in) :: name_ptr
			character(kind=c_char), pointer :: cstr(:)
			character(len=*), parameter :: target_name = "DrawingArea"
			integer :: i
			is_drawing_area_name = .false.
			if (.not. c_associated(name_ptr)) return
			do i = 1, len(target_name) + 1
				call c_f_pointer(name_ptr, cstr, [i])
				if (i <= len(target_name)) then
					if (cstr(i) /= target_name(i:i)) return
				else
					if (cstr(i) == c_null_char) is_drawing_area_name = .true.
				end if
			end do
		end function is_drawing_area_name

		! Linker-wrapped XtCreateManagedWidget (-Wl,--wrap=XtCreateManagedWidget) to capture DISLIN's DrawingArea Widget
		function wrap_XtCreateManagedWidget(name, widget_class, parent, args, num_args) &
			result(w) bind(c, name="__wrap_XtCreateManagedWidget")
			type(c_ptr), value :: name, widget_class, parent, args
			integer(c_int), value :: num_args
			type(c_ptr) :: w
			w = real_XtCreateManagedWidget(name, widget_class, parent, args, num_args)
			if (c_associated(w) .and. is_drawing_area_name(name)) then
				last_draw_widget = w
			end if
		end function wrap_XtCreateManagedWidget

		! Linker-wrapped qqwini (-Wl,--wrap=qqwini) to fix Linux DISLIN color-depth reset on 2nd+ DISINI:
		! DISINI resets ctx->color_depth (GETBPP) to 8 before calling qqwini, and when the X11 display is
		! already open (SETXID WIDGET mode), qqwini skips writing *out_bpp, causing TPRVAL/TPRINI to abort.
		subroutine wrap_qqwini(ctx, dev, p3, p4, p5, p6, p7, p8, p9, &
			out_bpp, p11, p12, p13, p14, p15) bind(c, name="__wrap_qqwini")
			type(c_ptr), value :: ctx
			integer(c_int), value :: dev
			type(c_ptr), value :: p3, p4, p5, p6, p7, p8, p9, out_bpp
			type(c_ptr), value :: p11, p12, p13, p14, p15
			integer(c_int), pointer :: bpp_ptr
			call real_qqwini(ctx, dev, p3, p4, p5, p6, p7, p8, p9, &
				out_bpp, p11, p12, p13, p14, p15)
			if (c_associated(out_bpp)) then
				call c_f_pointer(out_bpp, bpp_ptr)
				if (bpp_ptr > 8_c_int) then
					cached_screen_bpp = bpp_ptr
				else if (cached_screen_bpp > 8_c_int) then
					bpp_ptr = cached_screen_bpp
				end if
			end if
		end subroutine wrap_qqwini

		subroutine mypot()
			use defvar
			use plot
			character tmpstr*20

			if (isDrawing) return
			isDrawing = .true.
			if (GUI_mode/=2) then
				call drawmol
			else if (GUI_mode==2) then
				call drawplane(dp_init1,dp_end1,dp_init2,dp_end2,dp_init3,dp_end3)
				write(tmpstr,"(f8.2)") XVU
				call SWGTXT(idissetplaneXVU,tmpstr)
				write(tmpstr,"(f8.2)") YVU
				call SWGTXT(idissetplaneYVU,tmpstr)
			end if
			isDrawing = .false.
		end subroutine mypot

		subroutine x11_draw_event_handler(w, client_data, event_ptr, continue_to_dispatch) bind(c)
			use defvar
			use plot, only: rotate_view_screen
			type(c_ptr), value :: w, client_data, event_ptr
			integer(c_signed_char), intent(inout) :: continue_to_dispatch
			integer(c_int), pointer :: ev_type
			type(c_xbutton_event), pointer :: ev_btn
			type(c_xmotion_event), pointer :: ev_mot, ev_next
			integer(c_long), target :: ev_buf(24)
			integer(c_int) :: currx, curry, delx, dely
			real*8 :: ZVUtmp, XFACtmp

			if (.not. c_associated(event_ptr)) return
			call c_f_pointer(event_ptr, ev_type)

			select case (ev_type)
			case (BUTTON_PRESS)
				call c_f_pointer(event_ptr, ev_btn)
				! Only handle Left (1) and Right (3); leave wheel (4/5) and others for DISLIN (SWGCB3)
				if (ev_btn%button == 1 .or. ev_btn%button == 3) then
					if (drag_btn == 0) then
						drag_btn = ev_btn%button
						startx = ev_btn%x
						starty = ev_btn%y
						if (drag_btn == 1) then
							isShiftPressed = (iand(ev_btn%state, ShiftMask) /= 0)
							isCtrlPressed = (iand(ev_btn%state, ControlMask) /= 0)
						else
							isShiftPressed = .false.
							isCtrlPressed = .false.
						end if
						if (c_associated(ev_btn%display) .and. ev_btn%window /= 0) then
							if (drag_cursor /= 0) call XFreeCursor(ev_btn%display, drag_cursor)
							drag_cursor = XCreateFontCursor(ev_btn%display, XC_exchange)
							if (drag_cursor /= 0) call XDefineCursor(ev_btn%display, ev_btn%window, drag_cursor)
						end if
					end if
					continue_to_dispatch = 0_c_signed_char
				end if

			case (MOTION_NOTIFY)
				if (drag_btn /= 0 .and. .not. isDrawing) then
					call c_f_pointer(event_ptr, ev_mot)
					currx = ev_mot%x
					curry = ev_mot%y
					! Coalesce any queued MotionNotify events so heavy redraws stay responsive
					if (c_associated(ev_mot%display) .and. ev_mot%window /= 0) then
						do while (XCheckTypedWindowEvent(ev_mot%display, ev_mot%window, MOTION_NOTIFY, c_loc(ev_buf)) /= 0)
							call c_f_pointer(c_loc(ev_buf), ev_next)
							currx = ev_next%x
							curry = ev_next%y
						end do
					end if
					delx = currx - startx
					dely = curry - starty
					if (abs(delx) > 2 .or. abs(dely) > 2) then
						startx = currx
						starty = curry

						if (drag_btn == 3 .or. (drag_btn == 1 .and. isCtrlPressed)) then
							!Zoom in/out (drag up = zoom in, drag down = zoom out)
							if (iorthoview==0) then
								ZVUtmp = ZVU + dble(dely) * 0.01D0
								if (ZVUtmp>2D0) ZVU=ZVUtmp
							else
								XFACtmp = XFAC - dble(dely) * 0.002D0
								if (XFACtmp>0.05D0) XFAC=XFACtmp
							end if
							!Rotate along screen (GaussView style: drag right = clockwise)
							camrotang = camrotang - dble(delx) * 0.2D0
						else if (drag_btn == 1 .and. isShiftPressed) then
							ORIGIN_3D_X = ORIGIN_3D_X + delx * 2
							ORIGIN_3D_Y = ORIGIN_3D_Y + dely * 2
						else if (drag_btn == 1) then !Free 3D trackball rotation
							call rotate_view_screen(XVU,YVU,camrotang,dble(delx)*0.3D0,dble(dely)*0.3D0,0D0)
						end if

						call mypot()
					end if
					continue_to_dispatch = 0_c_signed_char
				end if

			case (BUTTON_RELEASE)
				call c_f_pointer(event_ptr, ev_btn)
				if (drag_btn /= 0 .and. ev_btn%button == drag_btn) then
					drag_btn = 0
					isShiftPressed = .false.
					isCtrlPressed = .false.
					if (c_associated(ev_btn%display) .and. ev_btn%window /= 0) then
						call XUndefineCursor(ev_btn%display, ev_btn%window)
						if (drag_cursor /= 0) then
							call XFreeCursor(ev_btn%display, drag_cursor)
							drag_cursor = 0
						end if
					end if
					continue_to_dispatch = 0_c_signed_char
				end if
			end select
		end subroutine x11_draw_event_handler

		subroutine bind_mouse_rotate(id)
			use dislin
			integer, intent(in) :: id
			integer :: ival
			integer(c_long) :: mask

			! Check GUI toolkit is OpenMotif/X11 (1=OpenMotif, 2=GTK, 3=Win32)
			call gwggui(ival)
			if (ival /= 1) return

			drag_btn = 0
			isShiftPressed = .false.
			isCtrlPressed = .false.
			isDrawing = .false.
			drag_cursor = 0

			if (c_associated(last_draw_widget)) then
				mask = ior(ior(BUTTON_PRESS_MASK, BUTTON_RELEASE_MASK), &
				           ior(BUTTON1_MOTION_MASK, BUTTON3_MOTION_MASK))
				call XtAddEventHandler(last_draw_widget, mask, 0_c_signed_char, &
				                       c_funloc(x11_draw_event_handler), c_null_ptr)
				last_draw_widget = c_null_ptr
			end if
		end subroutine bind_mouse_rotate

		subroutine mouse_rotate(id)
			integer, intent(in) :: id
			call bind_mouse_rotate(id)
		end subroutine mouse_rotate
	end module mouse_rotate_mod
#endif
#endif
