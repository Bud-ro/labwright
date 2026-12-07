with Lw.Row_Places; use Lw.Row_Places;
with Lw.Rules;            use Lw.Rules;
with Lw.Declared_Layouts; use Lw.Declared_Layouts;
with Lw.Declared_Write;   use Lw.Declared_Write;
with Lw.Declared_Decode;  use Lw.Declared_Decode;

package body Lw.Links is

   type Part_Kind is (Name_Part, Path_Part, Text_Part, Number_Part, Words_Part, Skip_Part);

   type Framing is (Name, Owners, Path, Pascal_Padded, Pascal, Counted, Fixed, Number, Many, Skip);

   type Slot is
     (Basic_Name, Basic_Path, Path_Empty_Tail, Basic_Tail, Two_Word, Vi_Reference_Flag, Vi_Reference, Typed_Tail,
      Offsets, Legacy_Offsets, Heap_Path, Sub_Vi_Name, Flag, Fixed_Skip, Name_Slot, Path_Slot, Boolean_Slot,
      String_Slot, Count_Slot, Api_Cache_Head, Api_Cache, Heap_Api_Offsets, File_Tail, Assembly_Path, Assembly_Name,
      Function_Name, Type_Descriptor, Top_Index, Member_Owners, Member_Length, Member_Tag, Member_Name, Guid);

   function Pad_Of (S : Slot) return Big is
     (case S is
        when Basic_Name | Member_Owners | Api_Cache_Head | Heap_Api_Offsets | File_Tail => 4,
        when Basic_Path | Assembly_Path => 2,
        when others => 0);

   function Framing_Of (S : Slot) return Framing is
     (case S is
        when Basic_Name | Name_Slot => Name,
        when Member_Owners => Owners,
        when Basic_Path | Heap_Path | Path_Slot | Assembly_Path => Path,
        when Sub_Vi_Name | Function_Name => Pascal_Padded,
        when Assembly_Name | Member_Name => Pascal,
        when Guid => Fixed,
        when String_Slot => Counted,
        when Two_Word | Vi_Reference_Flag | Flag | Boolean_Slot | Count_Slot | Top_Index | Member_Length
           | Member_Tag | Path_Empty_Tail | Basic_Tail | Vi_Reference | Typed_Tail | Fixed_Skip | Api_Cache_Head | Api_Cache
           | File_Tail => Number,
        when Offsets | Legacy_Offsets | Heap_Api_Offsets => Many,
        when Type_Descriptor => Skip);

   function Kind_Of (S : Slot) return Part_Kind is
     (case Framing_Of (S) is
        when Name | Owners => Name_Part,
        when Path => Path_Part,
        when Pascal_Padded | Pascal | Counted | Fixed => Text_Part,
        when Number => Number_Part,
        when Many => Words_Part,
        when Skip => Skip_Part);

   Kind_Vilb : constant U32 := 16#5649_4c42#;
   Kind_Ivov : constant U32 := 16#4956_4f56#;
   Kind_Iuvi : constant U32 := 16#4955_5649#;
   Kind_Vivi : constant U32 := 16#5649_5649#;
   Kind_Vicc : constant U32 := 16#5649_4343#;
   Kind_Vipv : constant U32 := 16#5649_5056#;
   Kind_Vipr : constant U32 := 16#5649_5052#;
   Kind_Viav : constant U32 := 16#5649_4156#;
   Kind_Bsvr : constant U32 := 16#4253_5652#;
   Kind_Tdcc : constant U32 := 16#5444_4343#;
   Kind_Pupv : constant U32 := 16#5055_5056#;
   Kind_Svvi : constant U32 := 16#5356_5649#;
   Kind_Xnvi : constant U32 := 16#584e_5649#;
   Kind_Viiv : constant U32 := 16#5649_4956#;
   Kind_Iuiv : constant U32 := 16#4955_4956#;
   Kind_V2cc : constant U32 := 16#5632_4343#;
   Kind_H2cc : constant U32 := 16#4832_4343#;
   Kind_Dssv : constant U32 := 16#4453_5356#;
   Kind_Dsvr : constant U32 := 16#4453_5672#;
   Kind_Dssc : constant U32 := 16#4453_5343#;
   Kind_Nscr : constant U32 := 16#4e53_4352#;
   Kind_Dsds : constant U32 := 16#4453_4453#;
   Kind_Dsef : constant U32 := 16#4453_4546#;
   Kind_Nexf : constant U32 := 16#4e45_5846#;
   Kind_Xnxi : constant U32 := 16#584e_5849#;
   Kind_Xcxi : constant U32 := 16#5843_5849#;
   Kind_Hxci : constant U32 := 16#4858_4349#;
   Kind_Vixn : constant U32 := 16#5649_584e#;
   Kind_Vixc : constant U32 := 16#5649_5843#;
   Kind_Vigv : constant U32 := 16#5649_4756#;
   Kind_Gugv : constant U32 := 16#4755_4756#;
   Kind_Eivr : constant U32 := 16#4569_5672#;
   Kind_Hper : constant U32 := 16#4870_4572#;
   Kind_Fppi : constant U32 := 16#4650_5049#;
   Kind_Ddpi : constant U32 := 16#4444_5049#;
   Kind_Vrpi : constant U32 := 16#5652_5049#;
   Kind_Tcpi : constant U32 := 16#5443_5049#;
   Kind_Dyom : constant U32 := 16#4479_4f4d#;
   Kind_Pnom : constant U32 := 16#504e_4f4d#;
   Kind_Drpi : constant U32 := 16#4452_5049#;
   Kind_Dopi : constant U32 := 16#444f_5049#;
   Kind_Vipi : constant U32 := 16#5649_5049#;
   Kind_Rvpi : constant U32 := 16#5256_5049#;
   Kind_Rcfl : constant U32 := 16#5243_464c#;
   Kind_Axvt : constant U32 := 16#4158_5654#;
   Kind_Axdt : constant U32 := 16#4158_4454#;
   Kind_Dnda : constant U32 := 16#444e_4441#;
   Kind_Dncl : constant U32 := 16#444e_434c#;
   Kind_Dnva : constant U32 := 16#444e_5641#;
   Kind_Dnvc : constant U32 := 16#444e_5643#;
   Kind_Vivr : constant U32 := 16#5649_5672#;
   Kind_Hpvr : constant U32 := 16#4870_5672#;

   Path_Forms : constant array (1 .. 3) of U32 := [16#5054_4830#, 16#5054_4831#, 16#5054_4832#];

   Root_At          : constant := 2;
   Name_At          : constant := 6;
   Count_Len        : constant := 4;
   Plain_Entries_At : constant := Name_At + Count_Len;
   Terminator_Len   : constant := 2;
   Terminator       : constant := 3;
   Min_Len          : constant := Plain_Entries_At + Terminator_Len;
   Unlibraried      : constant := 14;
   Entry_Format     : constant := 2;
   Entry_Head       : constant := 6;
   Max_Entries      : constant := 16#10000#;
   Max_Names        : constant := 4096;
   Max_String       : constant := 16#2000_0000#;
   Max_Offsets      : constant := 2 ** 20;
   Magic_Len        : constant := 4;
   Empty_Tail       : constant := 4;
   Member_Elements  : constant := 1;
   Member_Head      : constant := 2;
   Two_Word_Wide    : constant := 16#8000#;
   Unreferenced     : constant := 16#ff#;
   Word             : constant := 4;
   Half             : constant := 2;
   Guid_Len         : constant := 36;
   Decimal          : constant := 10;
   Nibble           : constant := 16;

   Kind_F    : constant := 0;
   Slot_F    : constant := 1;
   Value_F   : constant := 2;
   Extent_F  : constant := 3;
   Bytes_F   : constant := 4;
   Skipped_F : constant := 5;
   List_Version_F : constant := 1;
   Library_Flag_F : constant := 2;
   Root_F    : constant := 3;
   Library_F : constant := 4;
   Words_F   : constant := 5;
   Links_F   : constant := 6;
   Rest_F    : constant := 7;
   Link_Kind_F  : constant := 0;
   Link_Parts_F : constant := 1;

   type Version_Parts is record
      Major : Natural;
      Minor : Natural;
      Patch : Natural;
   end record;

   function Version_Of (W : U32) return Version_Parts is
     ((Major => Natural ((W / 2 ** 28) mod Nibble) * Decimal + Natural ((W / 2 ** 24) mod Nibble),
       Minor => Natural ((W / 2 ** 20) mod Nibble), Patch => Natural ((W / 2 ** 16) mod Nibble)));

   function From (V : Version_Parts; Major, Minor, Patch : Natural) return Boolean is
     (if V.Major /= Major then V.Major > Major elsif V.Minor /= Minor then V.Minor > Minor else V.Patch >= Patch);

   function Span_Get (Image : Row_Image; T : Table_Id; Slot_Index : Natural) return Span with
     Global => null
   is
      Ps : constant Place_Desc := Places (T);
   begin
      if Slot_Index < Ps.Count and then Fits (Max_Row, Ps.Items (Slot_Index).Offset, Span_Size) then
         return Get_Span (Image, Ps.Items (Slot_Index).Offset);
      end if;
      return Empty;
   end Span_Get;

   procedure Span_Put (Image : in out Row_Image; T : Table_Id; Slot_Index : Natural; Value : Span) with
     Global => null
   is
      Ps : constant Place_Desc := Places (T);
   begin
      if Slot_Index < Ps.Count and then Fits (Max_Row, Ps.Items (Slot_Index).Offset, Span_Size) then
         Set_Span (Image, Ps.Items (Slot_Index).Offset, Value);
      end if;
   end Span_Put;

   function Int_Get (Image : Row_Image; T : Table_Id; Slot_Index : Natural) return U32 with
     Global => null
   is
      Ps : constant Place_Desc := Places (T);
   begin
      if Slot_Index < Ps.Count and then Readable (Ps.Items (Slot_Index)) then
         return Get (Image, Ps.Items (Slot_Index));
      end if;
      return 0;
   end Int_Get;

   type Cursor is record
      Lo         : Big;
      Len        : Big;
      At_Pos     : Big;
      First_Part : Big;
      Stopped    : Boolean;
      Room       : Boolean;
      Padded     : Boolean;
      V          : Version_Parts;
   end record;

   function Same (Before : Cursor; After : Cursor) return Boolean is
     (After.Lo = Before.Lo and then After.Len = Before.Len and then After.V = Before.V);

   function Inv (Pool : Byte_Array; C : Cursor; Words : Word_Array; Texts : Text_Array; F : Fill) return Boolean is
     (Pool'First = 0 and then Pool'Length <= U32_Last and then Fits (Pool'Length, C.Lo, C.Len)
       and then C.Lo in 0 .. U32_Last
      and then C.Len in 0 .. U32_Last - C.Lo and then C.At_Pos in 0 .. C.Len
      and then Fits_Out (Words, Texts, F) and then C.First_Part >= 0);

   subtype Byte_Value is Big range 0 .. 255;
   subtype Half_Value is Big range 0 .. 65535;
   subtype Word_Value is Big range 0 .. U32_Last;

   function Byte_At (Pool : Byte_Array; C : Cursor; K : Big) return Byte_Value is (Big (Pool (C.Lo + K))) with
     Pre => Pool'First = 0 and then Fits (Pool'Length, C.Lo, C.Len) and then K in 0 .. C.Len - 1;

   function Be16_At (Pool : Byte_Array; C : Cursor; K : Big) return Half_Value is (Byte_At (Pool, C, K) * 2 ** 8 + Byte_At (Pool, C, K + 1)) with
     Pre => Pool'First = 0 and then Fits (Pool'Length, C.Lo, C.Len) and then K in 0 .. C.Len - 2;

   function Be32_At (Pool : Byte_Array; C : Cursor; K : Big) return Word_Value is (Be16_At (Pool, C, K) * 2 ** 16 + Be16_At (Pool, C, K + 2)) with
     Pre => Pool'First = 0 and then Fits (Pool'Length, C.Lo, C.Len) and then K in 0 .. C.Len - 4;

   function Need (C : Cursor; N : Big) return Boolean is (not C.Stopped and then N >= 0 and then N <= C.Len - C.At_Pos) with
     Pre => C.At_Pos in 0 .. C.Len;

   function Here (C : Cursor; K : Big; N : Big) return Span is ((First => U32 (C.Lo + K), Len => U32 (N))) with
     Pre => C.Lo in 0 .. U32_Last and then C.Len in 0 .. U32_Last - C.Lo and then K >= 0 and then N >= 0 and then K <= C.Len
       and then N <= C.Len - K;

   procedure Part (Pool : Byte_Array; C : in out Cursor; Words : Word_Array; Texts : Text_Array; Store : in out Byte_Array; Where : in out Region_Map; F : Fill; S : Slot; Value : U32; Extent : U32; Content : Span; Skipped : Span) with
     Pre  => Inv (Pool, C, Words, Texts, F),
     Post => Same (C'Old, C) and then Inv (Pool, C, Words, Texts, F) and then C.At_Pos = C'Old.At_Pos
   is
      Image : Row_Image := Blank;
      Ok    : Boolean;
   begin
      C.Padded := False;
      Set_Field (Image, T_Link_Part, Kind_F, U32 (Part_Kind'Pos (Kind_Of (S))));
      Set_Field (Image, T_Link_Part, Slot_F, U32 (Slot'Pos (S)));
      Set_Field (Image, T_Link_Part, Value_F, Value);
      Set_Field (Image, T_Link_Part, Extent_F, Extent);
      Span_Put (Image, T_Link_Part, Bytes_F, Content);
      Span_Put (Image, T_Link_Part, Skipped_F, Skipped);
      Append (Store, Where, T_Link_Part, Image, Ok);
      if not Ok then
         C.Stopped := True;
         C.Room := False;
      end if;
   end Part;

   procedure Skip (Pool : Byte_Array; C : in out Cursor; Words : Word_Array; Texts : Text_Array; Store : in out Byte_Array; Where : in out Region_Map; F : Fill; S : Slot; N : Big) with
     Pre  => Inv (Pool, C, Words, Texts, F),
     Post => Same (C'Old, C) and then Inv (Pool, C, Words, Texts, F)
   is
      Last  : Big;
      Image : Row_Image;
      Gone  : Span;
   begin
      if not Need (C, N) then
         C.Stopped := True;
         return;
      end if;
      if N = 0 then
         return;
      end if;
      Last := Count (Where, T_Link_Part) - 1;
      if not C.Padded and then Pad_Of (S) = 0 and then Last >= C.First_Part and then Last >= 0 then
         Image := Load (Store, Where, T_Link_Part, Last);
         Gone := Span_Get (Image, T_Link_Part, Skipped_F);
         if Int_Get (Image, T_Link_Part, Kind_F) = U32 (Part_Kind'Pos (Skip_Part))
           and then Big (Gone.First) + Big (Gone.Len) = C.Lo + C.At_Pos and then Big (Gone.Len) + N <= U32_Last
         then
            Gone.Len := Gone.Len + U32 (N);
            Span_Put (Image, T_Link_Part, Skipped_F, Gone);
            Save (Store, Where, T_Link_Part, Last, Image);
            C.At_Pos := C.At_Pos + N;
            return;
         end if;
      end if;
      Part (Pool, C, Words, Texts, Store, Where, F, S, 0, 0, Empty, Here (C, C.At_Pos, N));
      C.At_Pos := C.At_Pos + N;
   end Skip;

   procedure Number (Pool : Byte_Array; C : in out Cursor; Words : Word_Array; Texts : Text_Array; Store : in out Byte_Array; Where : in out Region_Map; F : Fill; S : Slot; Width : Big; Value : out Big) with
     Pre  => Inv (Pool, C, Words, Texts, F) and then Width in 1 .. Word,
     Post => Same (C'Old, C) and then Inv (Pool, C, Words, Texts, F) and then Value in 0 .. U32_Last
   is
   begin
      Value := 0;
      if not Need (C, Width) then
         C.Stopped := True;
         return;
      end if;
      for K in 0 .. Width - 1 loop
         pragma Loop_Invariant (Value in 0 .. U32_Last);
         Value := (Value mod 2 ** 24) * 2 ** 8 + Byte_At (Pool, C, C.At_Pos + K);
      end loop;
      Part (Pool, C, Words, Texts, Store, Where, F, S, U32 (Value), U32 (Width), Empty, Empty);
      C.At_Pos := C.At_Pos + Width;
   end Number;

   procedure Numbers (Pool : Byte_Array; C : in out Cursor; Words : Word_Array; Texts : Text_Array; Store : in out Byte_Array; Where : in out Region_Map; F : Fill; S : Slot; N : Big) with
     Pre  => Inv (Pool, C, Words, Texts, F) and then N >= 0,
     Post => Same (C'Old, C) and then Inv (Pool, C, Words, Texts, F)
   is
      Left  : Big := N;
      Width   : Big;
      Ignored : Big;
   begin
      if not Need (C, N) then
         C.Stopped := True;
         return;
      end if;
      while Left > 0 loop
         pragma Loop_Invariant (Same (C'Loop_Entry, C) and then Inv (Pool, C, Words, Texts, F) and then Left in 1 .. N);
         pragma Loop_Variant (Decreases => Left);
         Width := (if Left >= Word then Word elsif Left >= Half then Half else 1);
         Number (Pool, C, Words, Texts, Store, Where, F, S, Width, Ignored);
         Left := Left - Width;
      end loop;
   end Numbers;

   procedure Fixed_Text (Pool : Byte_Array; C : in out Cursor; Words : Word_Array; Texts : Text_Array; Store : in out Byte_Array; Where : in out Region_Map; F : Fill; S : Slot; N : Big) with
     Pre  => Inv (Pool, C, Words, Texts, F) and then N >= 0,
     Post => Same (C'Old, C) and then Inv (Pool, C, Words, Texts, F)
   is
   begin
      if not Need (C, N) then
         C.Stopped := True;
         return;
      end if;
      Part (Pool, C, Words, Texts, Store, Where, F, S, 0, 0, Here (C, C.At_Pos, N), Empty);
      C.At_Pos := C.At_Pos + N;
   end Fixed_Text;

   procedure Number (Pool : Byte_Array; C : in out Cursor; Words : Word_Array; Texts : Text_Array; Store : in out Byte_Array; Where : in out Region_Map; F : Fill; S : Slot; Width : Big) with
     Pre  => Inv (Pool, C, Words, Texts, F) and then Width in 1 .. Word,
     Post => Same (C'Old, C) and then Inv (Pool, C, Words, Texts, F)
   is
      Ignored : Big;
   begin
      Number (Pool, C, Words, Texts, Store, Where, F, S, Width, Ignored);
   end Number;

   procedure Word_Here (Pool : Byte_Array; C : in out Cursor; Words : Word_Array; Texts : Text_Array; F : Fill; Value : out Big) with
     Pre  => Inv (Pool, C, Words, Texts, F),
     Post => Same (C'Old, C) and then Inv (Pool, C, Words, Texts, F) and then Value in 0 .. U32_Last and then C.At_Pos = C'Old.At_Pos
       and then (if not C.Stopped then C.At_Pos <= C.Len - Word)
   is
   begin
      Value := 0;
      if not Need (C, Word) then
         C.Stopped := True;
         return;
      end if;
      Value := Be32_At (Pool, C, C.At_Pos);
   end Word_Here;

   procedure Pad (Pool : Byte_Array; C : in out Cursor; Words : Word_Array; Texts : Text_Array; F : Fill; Alignment : Big) with
     Pre  => Inv (Pool, C, Words, Texts, F) and then Alignment in 1 .. Word,
     Post => Same (C'Old, C) and then Inv (Pool, C, Words, Texts, F)
   is
      Over : constant Big := C.At_Pos mod Alignment;
   begin
      if Over /= 0 then
         if not Need (C, Alignment - Over) then
            C.Stopped := True;
            return;
         end if;
         for K in 0 .. Alignment - Over - 1 loop
            if Byte_At (Pool, C, C.At_Pos + K) /= 0 then
               C.Stopped := True;
               return;
            end if;
         end loop;
         C.At_Pos := C.At_Pos + Alignment - Over;
      end if;
      C.Padded := True;
   end Pad;

   procedure Add_Texts (Pool : Byte_Array; C : in out Cursor; Words : in out Word_Array; Texts : in out Text_Array; Store : in out Byte_Array; Where : in out Region_Map; F : in out Fill; N : Big) with
     Pre  => Inv (Pool, C, Words, Texts, F),
     Post => Same (C'Old, C) and then Inv (Pool, C, Words, Texts, F)
   is
      Image : Row_Image;
      L     : Big;
      R     : Reader := (Lo => C.Lo, Len => C.Len, At_Pos => 0, Ok => True, Room => True);
   begin
      for K in 1 .. N loop
         pragma Loop_Invariant (Inv (Pool, C, Words, Texts, F) and then Same (C'Loop_Entry, C));
         exit when C.Stopped;
         if not Need (C, 1) then
            C.Stopped := True;
            return;
         end if;
         L := Byte_At (Pool, C, C.At_Pos);
         if not Need (C, 1 + L) then
            C.Stopped := True;
            return;
         end if;
         Image := Blank;
         Set_Span (Image, 0, Here (C, C.At_Pos + 1, L));
         Add (T_Text, Image, Words, Texts, Store, Where, F, R);
         if not R.Ok then
            C.Stopped := True;
            C.Room := False;
            return;
         end if;
         C.At_Pos := C.At_Pos + 1 + L;
      end loop;
   end Add_Texts;

   procedure Qualified_Name (Pool : Byte_Array; C : in out Cursor; Words : in out Word_Array; Texts : in out Text_Array; Store : in out Byte_Array; Where : in out Region_Map; F : in out Fill; S : Slot) with
     Pre  => Inv (Pool, C, Words, Texts, F),
     Post => Same (C'Old, C) and then Inv (Pool, C, Words, Texts, F)
   is
      N     : Big;
      First : constant Big := F.Texts;
   begin
      Word_Here (Pool, C, Words, Texts, F, N);
      if C.Stopped or else N > Max_Names then
         C.Stopped := True;
         return;
      end if;
      C.At_Pos := C.At_Pos + Word;
      Add_Texts (Pool, C, Words, Texts, Store, Where, F, N);
      if not C.Stopped then
         Part (Pool, C, Words, Texts, Store, Where, F, S, U32 (First), U32 (N), Empty, Empty);
      end if;
   end Qualified_Name;

   procedure Pascal_Part (Pool : Byte_Array; C : in out Cursor; Words : Word_Array; Texts : Text_Array; Store : in out Byte_Array; Where : in out Region_Map; F : Fill; S : Slot) with
     Pre  => Inv (Pool, C, Words, Texts, F),
     Post => Same (C'Old, C) and then Inv (Pool, C, Words, Texts, F)
   is
      L : Big;
   begin
      if not Need (C, 1) then
         C.Stopped := True;
         return;
      end if;
      L := Byte_At (Pool, C, C.At_Pos);
      if not Need (C, 1 + L) then
         C.Stopped := True;
         return;
      end if;
      Part (Pool, C, Words, Texts, Store, Where, F, S, 0, 0, Here (C, C.At_Pos + 1, L), Empty);
      C.At_Pos := C.At_Pos + 1 + L;
   end Pascal_Part;

   procedure Member_Name (Pool : Byte_Array; C : in out Cursor; Words : in out Word_Array; Texts : in out Text_Array; Store : in out Byte_Array; Where : in out Region_Map; F : in out Fill) with
     Pre  => Inv (Pool, C, Words, Texts, F),
     Post => Same (C'Old, C) and then Inv (Pool, C, Words, Texts, F)
   is
      N     : Big;
      First : constant Big := F.Texts;
      Outer : Big;
   begin
      Word_Here (Pool, C, Words, Texts, F, N);
      if C.Stopped or else N < Member_Elements or else N > Max_Names then
         C.Stopped := True;
         return;
      end if;
      C.At_Pos := C.At_Pos + Word;
      Add_Texts (Pool, C, Words, Texts, Store, Where, F, N - Member_Elements);
      if C.Stopped then
         return;
      end if;
      Part (Pool, C, Words, Texts, Store, Where, F, Member_Owners, U32 (First), U32 (N - Member_Elements), Empty, Empty);
      if not Need (C, 1 + Member_Head) then
         C.Stopped := True;
         return;
      end if;
      Outer := Byte_At (Pool, C, C.At_Pos);
      if Outer < Member_Head or else Byte_At (Pool, C, C.At_Pos + Member_Head) /= Outer - Member_Head
        or else not Need (C, 1 + Outer)
      then
         C.Stopped := True;
         return;
      end if;
      Number (Pool, C, Words, Texts, Store, Where, F, Member_Length, 1);
      Number (Pool, C, Words, Texts, Store, Where, F, Member_Tag, 1);
      Pascal_Part (Pool, C, Words, Texts, Store, Where, F, Member_Name);
   end Member_Name;

   procedure Path_Record (Pool : Byte_Array; C : in out Cursor; Words : Word_Array; Texts : Text_Array; Store : in out Byte_Array; Where : in out Region_Map; F : Fill; S : Slot) with
     Pre  => Inv (Pool, C, Words, Texts, F),
     Post => Same (C'Old, C) and then Inv (Pool, C, Words, Texts, F)
   is
      Stated : Big;
      Magic  : Big;
   begin
      if not Need (C, Magic_Len + Word) then
         C.Stopped := True;
         return;
      end if;
      Magic := Be32_At (Pool, C, C.At_Pos);
      if Magic /= Big (Path_Forms (1)) and then Magic /= Big (Path_Forms (2)) and then Magic /= Big (Path_Forms (3)) then
         C.Stopped := True;
         return;
      end if;
      Stated := Be32_At (Pool, C, C.At_Pos + Magic_Len);
      if not Need (C, Magic_Len + Word + Stated) then
         C.Stopped := True;
         return;
      end if;
      Part (Pool, C, Words, Texts, Store, Where, F, S, U32 (Magic), 0, Here (C, C.At_Pos + Magic_Len + Word, Stated), Empty);
      C.At_Pos := C.At_Pos + Magic_Len + Word + Stated;
      if Stated = 0 then
         Numbers (Pool, C, Words, Texts, Store, Where, F, Path_Empty_Tail, Empty_Tail);
      end if;
   end Path_Record;

   procedure Pascal_Padded_Part (Pool : Byte_Array; C : in out Cursor; Words : Word_Array; Texts : Text_Array; Store : in out Byte_Array; Where : in out Region_Map; F : Fill; S : Slot) with
     Pre  => Inv (Pool, C, Words, Texts, F),
     Post => Same (C'Old, C) and then Inv (Pool, C, Words, Texts, F)
   is
      L     : Big;
      Total : Big;
   begin
      if not Need (C, 1) then
         C.Stopped := True;
         return;
      end if;
      L := Byte_At (Pool, C, C.At_Pos);
      Total := 1 + L + (if L mod 2 = 0 then 1 else 0);
      if not Need (C, Total) then
         C.Stopped := True;
         return;
      end if;
      if L mod 2 = 0 and then Byte_At (Pool, C, C.At_Pos + 1 + L) /= 0 then
         C.Stopped := True;
         return;
      end if;
      Part (Pool, C, Words, Texts, Store, Where, F, S, 0, 0, Here (C, C.At_Pos + 1, L), Empty);
      C.At_Pos := C.At_Pos + Total;
   end Pascal_Padded_Part;

   procedure String_Part (Pool : Byte_Array; C : in out Cursor; Words : Word_Array; Texts : Text_Array; Store : in out Byte_Array; Where : in out Region_Map; F : Fill) with
     Pre  => Inv (Pool, C, Words, Texts, F),
     Post => Same (C'Old, C) and then Inv (Pool, C, Words, Texts, F)
   is
      N : Big;
   begin
      Word_Here (Pool, C, Words, Texts, F, N);
      if C.Stopped or else N > Max_String or else not Need (C, Word + N) then
         C.Stopped := True;
         return;
      end if;
      Part (Pool, C, Words, Texts, Store, Where, F, String_Slot, 0, 0, Here (C, C.At_Pos + Word, N), Empty);
      C.At_Pos := C.At_Pos + Word + N;
   end String_Part;

   procedure Two_Word_Part (Pool : Byte_Array; C : in out Cursor; Words : Word_Array; Texts : Text_Array; Store : in out Byte_Array; Where : in out Region_Map; F : Fill; S : Slot) with
     Pre  => Inv (Pool, C, Words, Texts, F),
     Post => Same (C'Old, C) and then Inv (Pool, C, Words, Texts, F)
   is
   begin
      if not Need (C, Half) then
         C.Stopped := True;
         return;
      end if;
      Number (Pool, C, Words, Texts, Store, Where, F, S, (if Be16_At (Pool, C, C.At_Pos) >= Two_Word_Wide then Word else Half));
   end Two_Word_Part;

   procedure Boolean_Part (Pool : Byte_Array; C : in out Cursor; Words : Word_Array; Texts : Text_Array; Store : in out Byte_Array; Where : in out Region_Map; F : Fill) with
     Pre  => Inv (Pool, C, Words, Texts, F),
     Post => Same (C'Old, C) and then Inv (Pool, C, Words, Texts, F)
   is
   begin
      Number (Pool, C, Words, Texts, Store, Where, F, Boolean_Slot, (if From (C.V, 4, 5, 0) then 1 else Half));
   end Boolean_Part;

   procedure Count_Part (Pool : Byte_Array; C : in out Cursor; Words : Word_Array; Texts : Text_Array; Store : in out Byte_Array; Where : in out Region_Map; F : Fill; N : out Big) with
     Pre  => Inv (Pool, C, Words, Texts, F),
     Post => Same (C'Old, C) and then Inv (Pool, C, Words, Texts, F) and then N in 0 .. Max_Names
   is
   begin
      Number (Pool, C, Words, Texts, Store, Where, F, Count_Slot, Word, N);
      if N > Max_Names then
         C.Stopped := True;
         N := 0;
      end if;
   end Count_Part;

   procedure Offsets_Part (Pool : Byte_Array; C : in out Cursor; Words : in out Word_Array; Texts : in out Text_Array; Store : in out Byte_Array; Where : in out Region_Map; F : in out Fill; S : Slot) with
     Pre  => Inv (Pool, C, Words, Texts, F),
     Post => Same (C'Old, C) and then Inv (Pool, C, Words, Texts, F)
   is
      N     : Big;
      First : constant Big := F.Words;
      Image : Row_Image;
      R     : Reader := (Lo => C.Lo, Len => C.Len, At_Pos => 0, Ok => True, Room => True);
   begin
      Word_Here (Pool, C, Words, Texts, F, N);
      if C.Stopped or else N > Max_Offsets or else not Need (C, Word + Word * N) then
         C.Stopped := True;
         return;
      end if;
      for K in 0 .. N - 1 loop
         pragma Loop_Invariant (Inv (Pool, C, Words, Texts, F) and then C.At_Pos = C'Loop_Entry.At_Pos);
         Image := Blank;
         Set (Image, Word_At (0), U32 (Be32_At (Pool, C, C.At_Pos + Word + Word * K)));
         Add (T_Word, Image, Words, Texts, Store, Where, F, R);
         if not R.Ok then
            C.Stopped := True;
            C.Room := False;
            return;
         end if;
      end loop;
      Part (Pool, C, Words, Texts, Store, Where, F, S, U32 (First), U32 (N), Empty, Empty);
      C.At_Pos := C.At_Pos + Word + Word * N;
   end Offsets_Part;

   procedure Basic_Path_Part (Pool : Byte_Array; C : in out Cursor; Words : Word_Array; Texts : Text_Array; Store : in out Byte_Array; Where : in out Region_Map; F : Fill) with
     Pre  => Inv (Pool, C, Words, Texts, F),
     Post => Same (C'Old, C) and then Inv (Pool, C, Words, Texts, F)
   is
   begin
      Pad (Pool, C, Words, Texts, F, Half);
      Path_Record (Pool, C, Words, Texts, Store, Where, F, Basic_Path);
      if From (C.V, 8, 6, 0) then
         Numbers (Pool, C, Words, Texts, Store, Where, F, Basic_Tail, Word);
      elsif From (C.V, 8, 5, 0) then
         Numbers (Pool, C, Words, Texts, Store, Where, F, Basic_Tail, 1);
      end if;
   end Basic_Path_Part;

   procedure Basic (Pool : Byte_Array; C : in out Cursor; Words : in out Word_Array; Texts : in out Text_Array; Store : in out Byte_Array; Where : in out Region_Map; F : in out Fill) with
     Pre  => Inv (Pool, C, Words, Texts, F),
     Post => Same (C'Old, C) and then Inv (Pool, C, Words, Texts, F)
   is
   begin
      Pad (Pool, C, Words, Texts, F, Word);
      Qualified_Name (Pool, C, Words, Texts, Store, Where, F, Basic_Name);
      Basic_Path_Part (Pool, C, Words, Texts, Store, Where, F);
   end Basic;

   procedure Member_Basic (Pool : Byte_Array; C : in out Cursor; Words : in out Word_Array; Texts : in out Text_Array; Store : in out Byte_Array; Where : in out Region_Map; F : in out Fill) with
     Pre  => Inv (Pool, C, Words, Texts, F),
     Post => Same (C'Old, C) and then Inv (Pool, C, Words, Texts, F)
   is
   begin
      Pad (Pool, C, Words, Texts, F, Word);
      Member_Name (Pool, C, Words, Texts, Store, Where, F);
      Basic_Path_Part (Pool, C, Words, Texts, Store, Where, F);
   end Member_Basic;

   procedure Vi_Reference_Part (Pool : Byte_Array; C : in out Cursor; Words : Word_Array; Texts : Text_Array; Store : in out Byte_Array; Where : in out Region_Map; F : Fill) with
     Pre  => Inv (Pool, C, Words, Texts, F),
     Post => Same (C'Old, C) and then Inv (Pool, C, Words, Texts, F)
   is
      Flag_Value : Big := Unreferenced;
   begin
      if From (C.V, 14, 0, 0) then
         Number (Pool, C, Words, Texts, Store, Where, F, Vi_Reference_Flag, 1, Flag_Value);
      end if;
      if Flag_Value /= Unreferenced then
         return;
      end if;
      if From (C.V, 8, 0, 0) then
         Numbers (Pool, C, Words, Texts, Store, Where, F, Vi_Reference, 12);
      end if;
      if From (C.V, 6, 0, 0) then
         Numbers (Pool, C, Words, Texts, Store, Where, F, Vi_Reference, 12);
      end if;
   end Vi_Reference_Part;

   procedure Typed (Pool : Byte_Array; C : in out Cursor; Words : in out Word_Array; Texts : in out Text_Array; Store : in out Byte_Array; Where : in out Region_Map; F : in out Fill) with
     Pre  => Inv (Pool, C, Words, Texts, F),
     Post => Same (C'Old, C) and then Inv (Pool, C, Words, Texts, F)
   is
   begin
      if not From (C.V, 8, 0, 0) then
         C.Stopped := True;
         return;
      end if;
      Basic (Pool, C, Words, Texts, Store, Where, F);
      Two_Word_Part (Pool, C, Words, Texts, Store, Where, F, Two_Word);
      Vi_Reference_Part (Pool, C, Words, Texts, Store, Where, F);
      if From (C.V, 12, 0, 0) then
         Numbers (Pool, C, Words, Texts, Store, Where, F, Typed_Tail, Word);
      end if;
   end Typed;

   procedure Offset_Save (Pool : Byte_Array; C : in out Cursor; Words : in out Word_Array; Texts : in out Text_Array; Store : in out Byte_Array; Where : in out Region_Map; F : in out Fill) with
     Pre  => Inv (Pool, C, Words, Texts, F),
     Post => Same (C'Old, C) and then Inv (Pool, C, Words, Texts, F)
   is
   begin
      Typed (Pool, C, Words, Texts, Store, Where, F);
      if From (C.V, 8, 2, 0) then
         Offsets_Part (Pool, C, Words, Texts, Store, Where, F, Offsets);
      end if;
   end Offset_Save;

   procedure Heap_To_Vi (Pool : Byte_Array; C : in out Cursor; Words : in out Word_Array; Texts : in out Text_Array; Store : in out Byte_Array; Where : in out Region_Map; F : in out Fill) with
     Pre  => Inv (Pool, C, Words, Texts, F),
     Post => Same (C'Old, C) and then Inv (Pool, C, Words, Texts, F)
   is
   begin
      Offset_Save (Pool, C, Words, Texts, Store, Where, F);
      if not From (C.V, 8, 6, 0) then
         Offsets_Part (Pool, C, Words, Texts, Store, Where, F, Legacy_Offsets);
      end if;
      if From (C.V, 8, 2, 0) then
         Path_Record (Pool, C, Words, Texts, Store, Where, F, Heap_Path);
      end if;
   end Heap_To_Vi;

   procedure Class_Chain (Pool : Byte_Array; C : in out Cursor; Words : in out Word_Array; Texts : in out Text_Array; Store : in out Byte_Array; Where : in out Region_Map; F : in out Fill) with
     Pre  => Inv (Pool, C, Words, Texts, F),
     Post => Same (C'Old, C) and then Inv (Pool, C, Words, Texts, F)
   is
      N, M : Big;
   begin
      Count_Part (Pool, C, Words, Texts, Store, Where, F, N);
      for K in 1 .. N loop
         pragma Loop_Invariant (Inv (Pool, C, Words, Texts, F) and then Same (C'Loop_Entry, C));
         exit when C.Stopped;
         Qualified_Name (Pool, C, Words, Texts, Store, Where, F, Name_Slot);
         Path_Record (Pool, C, Words, Texts, Store, Where, F, Path_Slot);
         Count_Part (Pool, C, Words, Texts, Store, Where, F, M);
         for J in 1 .. M loop
            pragma Loop_Invariant (Inv (Pool, C, Words, Texts, F) and then Same (C'Loop_Entry, C));
            exit when C.Stopped;
            Qualified_Name (Pool, C, Words, Texts, Store, Where, F, Name_Slot);
            Path_Record (Pool, C, Words, Texts, Store, Where, F, Path_Slot);
         end loop;
      end loop;
   end Class_Chain;

   procedure Api_Cache_Part (Pool : Byte_Array; C : in out Cursor; Words : in out Word_Array; Texts : in out Text_Array; Store : in out Byte_Array; Where : in out Region_Map; F : in out Fill) with
     Pre  => Inv (Pool, C, Words, Texts, F),
     Post => Same (C'Old, C) and then Inv (Pool, C, Words, Texts, F)
   is
      N : Big;
   begin
      Pad (Pool, C, Words, Texts, F, Word);
      Numbers (Pool, C, Words, Texts, Store, Where, F, Api_Cache_Head, (if From (C.V, 8, 0, 0) then 8 else Word));
      if not From (C.V, 8, 0, 4) then
         Numbers (Pool, C, Words, Texts, Store, Where, F, Api_Cache, Word);
      end if;
      Numbers (Pool, C, Words, Texts, Store, Where, F, Api_Cache, 1);
      if From (C.V, 8, 1, 0) then
         Numbers (Pool, C, Words, Texts, Store, Where, F, Api_Cache, 1);
      end if;
      if From (C.V, 9, 0, 0) then
         Numbers (Pool, C, Words, Texts, Store, Where, F, Api_Cache, 1);
      end if;
      String_Part (Pool, C, Words, Texts, Store, Where, F);
      if C.V.Major >= 16 then
         Count_Part (Pool, C, Words, Texts, Store, Where, F, N);
         for K in 1 .. N loop
            pragma Loop_Invariant (Inv (Pool, C, Words, Texts, F) and then Same (C'Loop_Entry, C));
            exit when C.Stopped;
            Qualified_Name (Pool, C, Words, Texts, Store, Where, F, Name_Slot);
            Path_Record (Pool, C, Words, Texts, Store, Where, F, Path_Slot);
            Numbers (Pool, C, Words, Texts, Store, Where, F, Api_Cache, 1);
         end loop;
         Numbers (Pool, C, Words, Texts, Store, Where, F, Api_Cache, 1);
      end if;
      if C.V.Major >= 20 then
         Class_Chain (Pool, C, Words, Texts, Store, Where, F);
      end if;
   end Api_Cache_Part;

   procedure Type_Descriptors (Pool : Byte_Array; C : in out Cursor; Words : Word_Array; Texts : Text_Array; Store : in out Byte_Array; Where : in out Region_Map; F : Fill) with
     Pre  => Inv (Pool, C, Words, Texts, F),
     Post => Same (C'Old, C) and then Inv (Pool, C, Words, Texts, F)
   is
      N    : Big;
      Size : Big;
      Top  : Big;
   begin
      Count_Part (Pool, C, Words, Texts, Store, Where, F, N);
      for K in 1 .. N loop
         pragma Loop_Invariant (Inv (Pool, C, Words, Texts, F) and then Same (C'Loop_Entry, C));
         exit when C.Stopped;
         if not Need (C, Half) then
            C.Stopped := True;
            return;
         end if;
         Size := Be16_At (Pool, C, C.At_Pos);
         if Size < Word then
            C.Stopped := True;
            return;
         end if;
         Skip (Pool, C, Words, Texts, Store, Where, F, Type_Descriptor, Size);
      end loop;
      if not Need (C, Half) then
         C.Stopped := True;
         return;
      end if;
      Top := Be16_At (Pool, C, C.At_Pos);
      Two_Word_Part (Pool, C, Words, Texts, Store, Where, F, Top_Index);
      if Top /= 0 then
         Two_Word_Part (Pool, C, Words, Texts, Store, Where, F, Two_Word);
      end if;
   end Type_Descriptors;

   procedure Heap_To_File (Pool : Byte_Array; C : in out Cursor; Words : in out Word_Array; Texts : in out Text_Array; Store : in out Byte_Array; Where : in out Region_Map; F : in out Fill) with
     Pre  => Inv (Pool, C, Words, Texts, F),
     Post => Same (C'Old, C) and then Inv (Pool, C, Words, Texts, F)
   is
   begin
      Basic (Pool, C, Words, Texts, Store, Where, F);
      String_Part (Pool, C, Words, Texts, Store, Where, F);
      Pad (Pool, C, Words, Texts, F, Word);
      Numbers (Pool, C, Words, Texts, Store, Where, F, File_Tail, Word);
      Offsets_Part (Pool, C, Words, Texts, Store, Where, F, Offsets);
   end Heap_To_File;

   procedure Heap_To_Resource_File (Pool : Byte_Array; C : in out Cursor; Words : in out Word_Array; Texts : in out Text_Array; Store : in out Byte_Array; Where : in out Region_Map; F : in out Fill) with
     Pre  => Inv (Pool, C, Words, Texts, F),
     Post => Same (C'Old, C) and then Inv (Pool, C, Words, Texts, F)
   is
      N : Big;
   begin
      Heap_To_File (Pool, C, Words, Texts, Store, Where, F);
      Count_Part (Pool, C, Words, Texts, Store, Where, F, N);
      for K in 1 .. N loop
         pragma Loop_Invariant (Inv (Pool, C, Words, Texts, F) and then Same (C'Loop_Entry, C));
         exit when C.Stopped;
         Type_Descriptors (Pool, C, Words, Texts, Store, Where, F);
         Numbers (Pool, C, Words, Texts, Store, Where, F, Fixed_Skip, Word);
      end loop;
   end Heap_To_Resource_File;

   procedure Assembly_Path_Part (Pool : Byte_Array; C : in out Cursor; Words : Word_Array; Texts : Text_Array; Store : in out Byte_Array; Where : in out Region_Map; F : Fill) with
     Pre  => Inv (Pool, C, Words, Texts, F),
     Post => Same (C'Old, C) and then Inv (Pool, C, Words, Texts, F)
   is
   begin
      if not From (C.V, 10, 0, 0) then
         return;
      end if;
      Pad (Pool, C, Words, Texts, F, Half);
      Path_Record (Pool, C, Words, Texts, Store, Where, F, Assembly_Path);
   end Assembly_Path_Part;

   procedure Heap_To_Assembly (Pool : Byte_Array; C : in out Cursor; Words : in out Word_Array; Texts : in out Text_Array; Store : in out Byte_Array; Where : in out Region_Map; F : in out Fill) with
     Pre  => Inv (Pool, C, Words, Texts, F),
     Post => Same (C'Old, C) and then Inv (Pool, C, Words, Texts, F)
   is
   begin
      Offset_Save (Pool, C, Words, Texts, Store, Where, F);
      if From (C.V, 8, 5, 0) then
         Assembly_Path_Part (Pool, C, Words, Texts, Store, Where, F);
         return;
      end if;
      Numbers (Pool, C, Words, Texts, Store, Where, F, Fixed_Skip, Word);
      for K in 1 .. 4 loop
         pragma Loop_Invariant (Inv (Pool, C, Words, Texts, F) and then Same (C'Loop_Entry, C));
         Pascal_Part (Pool, C, Words, Texts, Store, Where, F, Assembly_Name);
      end loop;
      Numbers (Pool, C, Words, Texts, Store, Where, F, Fixed_Skip, Word);
   end Heap_To_Assembly;

   procedure External_Io (Pool : Byte_Array; C : in out Cursor; Words : in out Word_Array; Texts : in out Text_Array; Store : in out Byte_Array; Where : in out Region_Map; F : in out Fill; Heap : Boolean) with
     Pre  => Inv (Pool, C, Words, Texts, F),
     Post => Same (C'Old, C) and then Inv (Pool, C, Words, Texts, F)
   is
   begin
      Basic (Pool, C, Words, Texts, Store, Where, F);
      String_Part (Pool, C, Words, Texts, Store, Where, F);
      Numbers (Pool, C, Words, Texts, Store, Where, F, Fixed_Skip, Word);
      String_Part (Pool, C, Words, Texts, Store, Where, F);
      if Heap then
         Offsets_Part (Pool, C, Words, Texts, Store, Where, F, Offsets);
      end if;
      String_Part (Pool, C, Words, Texts, Store, Where, F);
      Boolean_Part (Pool, C, Words, Texts, Store, Where, F);
   end External_Io;

   procedure Variable (Pool : Byte_Array; C : in out Cursor; Words : in out Word_Array; Texts : in out Text_Array; Store : in out Byte_Array; Where : in out Region_Map; F : in out Fill; Heap : Boolean) with
     Pre  => Inv (Pool, C, Words, Texts, F),
     Post => Same (C'Old, C) and then Inv (Pool, C, Words, Texts, F)
   is
   begin
      Basic (Pool, C, Words, Texts, Store, Where, F);
      for K in 1 .. 3 loop
         pragma Loop_Invariant (Inv (Pool, C, Words, Texts, F) and then Same (C'Loop_Entry, C));
         String_Part (Pool, C, Words, Texts, Store, Where, F);
      end loop;
      if Heap then
         Offsets_Part (Pool, C, Words, Texts, Store, Where, F, Offsets);
      end if;
      String_Part (Pool, C, Words, Texts, Store, Where, F);
      Numbers (Pool, C, Words, Texts, Store, Where, F, Fixed_Skip, Word);
      String_Part (Pool, C, Words, Texts, Store, Where, F);
      Numbers (Pool, C, Words, Texts, Store, Where, F, Fixed_Skip, 16);
      String_Part (Pool, C, Words, Texts, Store, Where, F);
      Numbers (Pool, C, Words, Texts, Store, Where, F, Fixed_Skip, Word);
   end Variable;

   procedure Heap_Api (Pool : Byte_Array; C : in out Cursor; Words : in out Word_Array; Texts : in out Text_Array; Store : in out Byte_Array; Where : in out Region_Map; F : in out Fill) with
     Pre  => Inv (Pool, C, Words, Texts, F),
     Post => Same (C'Old, C) and then Inv (Pool, C, Words, Texts, F)
   is
   begin
      Member_Basic (Pool, C, Words, Texts, Store, Where, F);
      if From (C.V, 8, 0, 3) then
         Api_Cache_Part (Pool, C, Words, Texts, Store, Where, F);
      end if;
      Pad (Pool, C, Words, Texts, F, Word);
      Offsets_Part (Pool, C, Words, Texts, Store, Where, F, Heap_Api_Offsets);
   end Heap_Api;

   procedure Compile_Symbol (Pool : Byte_Array; C : in out Cursor; Words : Word_Array; Texts : Text_Array; Store : in out Byte_Array; Where : in out Region_Map; F : Fill) with
     Pre  => Inv (Pool, C, Words, Texts, F),
     Post => Same (C'Old, C) and then Inv (Pool, C, Words, Texts, F)
   is
   begin
      String_Part (Pool, C, Words, Texts, Store, Where, F);
      String_Part (Pool, C, Words, Texts, Store, Where, F);
      Boolean_Part (Pool, C, Words, Texts, Store, Where, F);
   end Compile_Symbol;

   procedure External_Function (Pool : Byte_Array; C : in out Cursor; Words : in out Word_Array; Texts : in out Text_Array; Store : in out Byte_Array; Where : in out Region_Map; F : in out Fill) with
     Pre  => Inv (Pool, C, Words, Texts, F),
     Post => Same (C'Old, C) and then Inv (Pool, C, Words, Texts, F)
   is
   begin
      if not From (C.V, 8, 0, 3) then
         Offset_Save (Pool, C, Words, Texts, Store, Where, F);
         return;
      end if;
      Basic (Pool, C, Words, Texts, Store, Where, F);
      Offsets_Part (Pool, C, Words, Texts, Store, Where, F, Offsets);
      Pascal_Padded_Part (Pool, C, Words, Texts, Store, Where, F, Function_Name);
      Numbers (Pool, C, Words, Texts, Store, Where, F, Fixed_Skip, Half);
      if From (C.V, 11, 0, 3) then
         Boolean_Part (Pool, C, Words, Texts, Store, Where, F);
      end if;
   end External_Function;

   procedure Entry_Body (Pool : Byte_Array; C : in out Cursor; Words : in out Word_Array; Texts : in out Text_Array; Store : in out Byte_Array; Where : in out Region_Map; F : in out Fill; Kind : U32) with
     Pre  => Inv (Pool, C, Words, Texts, F),
     Post => Same (C'Old, C) and then Inv (Pool, C, Words, Texts, F)
   is
      Flag_Value : Big;
   begin
      if Kind = Kind_Vilb or else Kind = Kind_Ivov then
         Basic (Pool, C, Words, Texts, Store, Where, F);
      elsif Kind = Kind_Iuvi then
         if From (C.V, 8, 2, 0) then
            Heap_To_Vi (Pool, C, Words, Texts, Store, Where, F);
         else
            Offset_Save (Pool, C, Words, Texts, Store, Where, F);
         end if;
         if From (C.V, 8, 0, 0) then
            Pascal_Padded_Part (Pool, C, Words, Texts, Store, Where, F, Sub_Vi_Name);
         end if;
      elsif Kind = Kind_Vivi then
         Typed (Pool, C, Words, Texts, Store, Where, F);
         if From (C.V, 10, 0, 0) then
            Number (Pool, C, Words, Texts, Store, Where, F, Flag, 1, Flag_Value);
            if not C.Stopped and then Flag_Value /= 0 then
               Fixed_Text (Pool, C, Words, Texts, Store, Where, F, Guid, Guid_Len);
            end if;
         end if;
      elsif Kind = Kind_Vicc or else Kind = Kind_Vipv or else Kind = Kind_Vipr or else Kind = Kind_Viav then
         Typed (Pool, C, Words, Texts, Store, Where, F);
      elsif Kind = Kind_Bsvr then
         Typed (Pool, C, Words, Texts, Store, Where, F);
         Numbers (Pool, C, Words, Texts, Store, Where, F, Fixed_Skip, Word);
      elsif Kind = Kind_Tdcc or else Kind = Kind_Pupv or else Kind = Kind_Svvi then
         Heap_To_Vi (Pool, C, Words, Texts, Store, Where, F);
      elsif Kind = Kind_Xnvi then
         Heap_To_Vi (Pool, C, Words, Texts, Store, Where, F);
         String_Part (Pool, C, Words, Texts, Store, Where, F);
      elsif Kind = Kind_Viiv then
         Typed (Pool, C, Words, Texts, Store, Where, F);
         Qualified_Name (Pool, C, Words, Texts, Store, Where, F, Name_Slot);
         Path_Record (Pool, C, Words, Texts, Store, Where, F, Path_Slot);
         Boolean_Part (Pool, C, Words, Texts, Store, Where, F);
      elsif Kind = Kind_Iuiv then
         Heap_To_Vi (Pool, C, Words, Texts, Store, Where, F);
         Numbers (Pool, C, Words, Texts, Store, Where, F, Fixed_Skip, Half);
      elsif Kind = Kind_V2cc then
         Basic (Pool, C, Words, Texts, Store, Where, F);
         Compile_Symbol (Pool, C, Words, Texts, Store, Where, F);
      elsif Kind = Kind_H2cc then
         Offset_Save (Pool, C, Words, Texts, Store, Where, F);
         Compile_Symbol (Pool, C, Words, Texts, Store, Where, F);
      elsif Kind = Kind_Dssv or else Kind = Kind_Dsvr or else Kind = Kind_Dssc or else Kind = Kind_Nscr then
         Offset_Save (Pool, C, Words, Texts, Store, Where, F);
      elsif Kind = Kind_Dsds then
         Offset_Save (Pool, C, Words, Texts, Store, Where, F);
         if From (C.V, 8, 6, 0) then
            Offsets_Part (Pool, C, Words, Texts, Store, Where, F, Offsets);
         end if;
      elsif Kind = Kind_Dsef or else Kind = Kind_Nexf then
         External_Function (Pool, C, Words, Texts, Store, Where, F);
      elsif Kind = Kind_Xnxi or else Kind = Kind_Xcxi or else Kind = Kind_Hxci then
         Offset_Save (Pool, C, Words, Texts, Store, Where, F);
         if From (C.V, 8, 6, 0) then
            Numbers (Pool, C, Words, Texts, Store, Where, F, Fixed_Skip, 12);
         end if;
      elsif Kind = Kind_Vixn or else Kind = Kind_Vixc then
         if From (C.V, 8, 0, 0) then
            Basic (Pool, C, Words, Texts, Store, Where, F);
         else
            Offset_Save (Pool, C, Words, Texts, Store, Where, F);
         end if;
         Numbers (Pool, C, Words, Texts, Store, Where, F, Fixed_Skip, 12);
      elsif Kind = Kind_Vigv then
         Typed (Pool, C, Words, Texts, Store, Where, F);
         Numbers (Pool, C, Words, Texts, Store, Where, F, Fixed_Skip, 36);
      elsif Kind = Kind_Gugv then
         Heap_To_Vi (Pool, C, Words, Texts, Store, Where, F);
         Numbers (Pool, C, Words, Texts, Store, Where, F, Fixed_Skip, 38);
      elsif Kind = Kind_Eivr then
         External_Io (Pool, C, Words, Texts, Store, Where, F, False);
      elsif Kind = Kind_Hper then
         External_Io (Pool, C, Words, Texts, Store, Where, F, True);
      elsif Kind = Kind_Fppi or else Kind = Kind_Ddpi or else Kind = Kind_Vrpi or else Kind = Kind_Tcpi
        or else Kind = Kind_Dyom or else Kind = Kind_Pnom or else Kind = Kind_Drpi or else Kind = Kind_Dopi
      then
         Heap_Api (Pool, C, Words, Texts, Store, Where, F);
      elsif Kind = Kind_Vipi or else Kind = Kind_Rvpi then
         Member_Basic (Pool, C, Words, Texts, Store, Where, F);
         Api_Cache_Part (Pool, C, Words, Texts, Store, Where, F);
      elsif Kind = Kind_Rcfl then
         Heap_To_Resource_File (Pool, C, Words, Texts, Store, Where, F);
      elsif Kind = Kind_Axvt or else Kind = Kind_Axdt then
         Offset_Save (Pool, C, Words, Texts, Store, Where, F);
         Numbers (Pool, C, Words, Texts, Store, Where, F, Fixed_Skip, 40);
      elsif Kind = Kind_Dnda or else Kind = Kind_Dncl then
         Heap_To_Assembly (Pool, C, Words, Texts, Store, Where, F);
      elsif Kind = Kind_Dnva or else Kind = Kind_Dnvc then
         Basic (Pool, C, Words, Texts, Store, Where, F);
         Assembly_Path_Part (Pool, C, Words, Texts, Store, Where, F);
      elsif Kind = Kind_Vivr then
         Variable (Pool, C, Words, Texts, Store, Where, F, False);
      elsif Kind = Kind_Hpvr then
         Variable (Pool, C, Words, Texts, Store, Where, F, True);
      else
         C.Stopped := True;
      end if;
   end Entry_Body;

   type Marks_Of is record
      Links : Big;
      Parts : Big;
      Texts : Big;
      Words : Big;
   end record;

   function Mark_Now (Where : Region_Map; F : Fill) return Marks_Of is
     ((Links => Count (Where, T_Link), Parts => Count (Where, T_Link_Part), Texts => F.Texts, Words => F.Words));

   procedure Restore (Pool : Byte_Array; C : Cursor; Words : Word_Array; Texts : Text_Array; Where : in out Region_Map; F : in out Fill; M : Marks_Of) with
     Pre  => Inv (Pool, C, Words, Texts, F),
     Post => Inv (Pool, C, Words, Texts, F)
   is
   begin
      if M.Links in 0 .. Count (Where, T_Link) then
         Truncate (Where, T_Link, M.Links);
      end if;
      if M.Parts in 0 .. Count (Where, T_Link_Part) then
         Truncate (Where, T_Link_Part, M.Parts);
      end if;
      if M.Texts in 0 .. F.Texts then
         F.Texts := M.Texts;
      end if;
      if M.Words in 0 .. F.Words then
         F.Words := M.Words;
      end if;
   end Restore;

   procedure One (Pool : Byte_Array; C : in out Cursor; Words : in out Word_Array; Texts : in out Text_Array; Store : in out Byte_Array; Where : in out Region_Map; F : in out Fill; Last : Big) with
     Pre  => Inv (Pool, C, Words, Texts, F) and then Last in 0 .. C.Len,
     Post => Same (C'Old, C) and then Inv (Pool, C, Words, Texts, F)
   is
      Kind   : U32;
      Parts  : Big;
      Image  : Row_Image := Blank;
      Ok     : Boolean;
   begin
      if Last - C.At_Pos < Entry_Head or else C.At_Pos > Last or else not Need (C, Entry_Head) then
         C.Stopped := True;
         return;
      end if;
      if Be16_At (Pool, C, C.At_Pos) /= Entry_Format then
         C.Stopped := True;
         return;
      end if;
      Kind := U32 (Be32_At (Pool, C, C.At_Pos + Half));
      C.At_Pos := C.At_Pos + Entry_Head;
      Parts := Count (Where, T_Link_Part);
      C.First_Part := Parts;
      C.Padded := False;
      Entry_Body (Pool, C, Words, Texts, Store, Where, F, Kind);
      if C.Stopped or else C.At_Pos > Last then
         C.Stopped := True;
         return;
      end if;
      Set_Field (Image, T_Link, Link_Kind_F, Kind);
      if Parts not in 0 .. Count (Where, T_Link_Part) then
         C.Stopped := True;
         return;
      end if;
      Span_Put (Image, T_Link, Link_Parts_F, (First => U32 (Parts), Len => U32 (Count (Where, T_Link_Part) - Parts)));
      Append (Store, Where, T_Link, Image, Ok);
      if not Ok then
         C.Stopped := True;
         C.Room := False;
      end if;
   end One;

   procedure Walk (Pool : Byte_Array; C : in out Cursor; Words : in out Word_Array; Texts : in out Text_Array; Store : in out Byte_Array; Where : in out Region_Map; F : in out Fill; Entries : Big; Start : Big; Done : out Big; Stop : out Big; Found : out Boolean) with
     Pre  => Inv (Pool, C, Words, Texts, F) and then Start in 0 .. C.Len and then C.Len >= Terminator_Len,
     Post => Same (C'Old, C) and then Inv (Pool, C, Words, Texts, F) and then Done in 0 .. Max_Entries
   is
      Last      : constant Big := C.Len - Terminator_Len;
      Entry_At  : Big;
      Last_At   : Big := Start;
      M         : Marks_Of;
      Last_Mark : Marks_Of;
   begin
      Done := 0;
      Stop := -1;
      Found := False;
      if Start > Last or else Entries > Max_Entries then
         return;
      end if;
      C.At_Pos := Start;
      Last_Mark := Mark_Now (Where, F);
      for K in 1 .. Entries loop
         pragma Loop_Invariant (Inv (Pool, C, Words, Texts, F) and then Same (C'Loop_Entry, C) and then Done in 0 .. K - 1);
         Entry_At := C.At_Pos;
         M := Mark_Now (Where, F);
         One (Pool, C, Words, Texts, Store, Where, F, Last);
         if C.Stopped then
            if not C.Room then
               return;
            end if;
            C.Stopped := False;
            Restore (Pool, C, Words, Texts, Where, F, M);
            if Done = 0 then
               return;
            end if;
            Stop := Entry_At;
            Found := True;
            return;
         end if;
         Last_At := Entry_At;
         Last_Mark := M;
         Done := Done + 1;
      end loop;
      if C.At_Pos = Last then
         Found := True;
         return;
      end if;
      if Done <= 1 then
         return;
      end if;
      Restore (Pool, C, Words, Texts, Where, F, Last_Mark);
      Done := Done - 1;
      Stop := Last_At;
      Found := True;
   end Walk;

   procedure Deviate
     (C : in out Cursor; Deviations : in out Deviation_Array; Dev_Count : in out Big; Rule_Of : Rule; Index : Big;
      Content : Span)
   with
     Pre  => Deviations'First = 0 and then Dev_Count in 0 .. Deviations'Length,
     Post => Dev_Count in 0 .. Deviations'Length and then Same (C'Old, C)
   is
   begin
      if Dev_Count >= Deviations'Length or else Index not in 0 .. U32_Last then
         C.Room := False;
         return;
      end if;
      Deviations (Dev_Count) :=
        (Rule => Code (Rule_Of), Table => Code (T_Link_List), Row => U32 (Index), Content => Content);
      Dev_Count := Dev_Count + 1;
   end Deviate;


   procedure Library_Words
     (Pool     : Byte_Array;
      C        : Cursor;
      Words_At : Big;
      Words    : in out Word_Array;
      Texts    : in out Text_Array;
      Store    : in out Byte_Array;
      Where    : in out Region_Map;
      F        : in out Fill;
      Ok       : out Boolean)
   with
     Pre  => Inv (Pool, C, Words, Texts, F) and then Words_At >= 0,
     Post => Inv (Pool, C, Words, Texts, F) and then F.Words >= F'Old.Words
   is
      Wn   : Big;
      Elem : Row_Image;
      R    : Reader := (Lo => C.Lo, Len => C.Len, At_Pos => 0, Ok => True, Room => True);
   begin
      Ok := False;
      if Words_At > C.Len - Half then
         return;
      end if;
      Wn := Be16_At (Pool, C, Words_At);
      if Wn > (C.Len - Words_At - Half) / Half then
         return;
      end if;
      for K in 0 .. Wn - 1 loop
         pragma Loop_Invariant (Inv (Pool, C, Words, Texts, F) and then F.Words >= F'Loop_Entry.Words);
         Elem := Blank;
         Set (Elem, Word_At (0), U32 (Be16_At (Pool, C, Words_At + Half + Half * K)));
         Add (T_Word, Elem, Words, Texts, Store, Where, F, R);
         if not R.Ok then
            return;
         end if;
      end loop;
      Ok := True;
   end Library_Words;

   procedure Try_Place
     (Pool       : Byte_Array;
      Start      : Cursor;
      Section    : U32;
      Place      : Big;
      Library    : Boolean;
      Words      : in out Word_Array;
      Texts      : in out Text_Array;
      Store      : in out Byte_Array;
      Where      : in out Region_Map;
      F          : in out Fill;
      Deviations : in out Deviation_Array;
      Dev_Count  : in out Big;
      Row        : out Big;
      Stop_At    : out Big;
      Result     : out Outcome)
   with
     Pre  => Deviations'First = 0 and then Inv (Pool, Start, Words, Texts, F)
       and then Dev_Count in 0 .. Deviations'Length
       and then Place in Count_Len .. Start.Len and then Start.Len >= Min_Len,
     Post => Fits_Out (Words, Texts, F) and then Dev_Count in 0 .. Deviations'Length
   is
      C       : Cursor := Start;
      M       : constant Marks_Of := Mark_Now (Where, F);
      Entries : constant Big := Be32_At (Pool, Start, Place - Count_Len);
      Links_0 : constant Length := Count (Where, T_Link);
      Done    : Big;
      Stop    : Big;
      Found   : Boolean;
      Image   : Row_Image := Blank;
      Words_0 : Length;
      Name_Len : constant Big := Byte_At (Pool, Start, Name_At);
      Index   : Length;
      Last    : constant Big := Start.Len - Terminator_Len;
      Ok      : Boolean;
   begin
      Row := 0;
      Stop_At := -1;
      Result := Undecoded;
      C.Padded := False;
      C.First_Part := 0;
      Walk (Pool, C, Words, Texts, Store, Where, F, Entries, Place, Done, Stop, Found);
      if not C.Room then
         Result := No_Room;
         return;
      end if;
      if not Found then
         Restore (Pool, C, Words, Texts, Where, F, M);
         return;
      end if;
      Set_Field (Image, T_Link_List, Section_Slot, Section);
      Set_Field (Image, T_Link_List, List_Version_F, U32 (Be16_At (Pool, C, 0)));
      Set_Field (Image, T_Link_List, Library_Flag_F, (if Library then 1 else 0));
      Set_Field (Image, T_Link_List, Root_F, U32 (Be32_At (Pool, C, Root_At)));
      Words_0 := F.Words;
      if Library then
         if Name_Len > C.Len - Name_At - 1 then
            Result := No_Room;
            return;
         end if;
         Span_Put (Image, T_Link_List, Library_F, Here (C, Name_At + 1, Name_Len));
         Library_Words (Pool, C, Name_At + 1 + Name_Len + ((1 + Name_Len) mod 2), Words, Texts, Store, Where, F, Ok);
         if not Ok then
            Result := No_Room;
            return;
         end if;
      end if;
      Span_Put (Image, T_Link_List, Words_F, (First => U32 (Words_0), Len => U32 (F.Words - Words_0)));
      Span_Put (Image, T_Link_List, Links_F, (First => U32 (Links_0), Len => U32 (Done)));
      Index := Count (Where, T_Link_List);
      if Stop in 0 .. C.Len then
         Span_Put (Image, T_Link_List, Rest_F, Here (C, Stop, C.Len - Stop));
      elsif Be16_At (Pool, C, Last) /= Terminator then
         Deviate (C, Deviations, Dev_Count, Link_Terminator, Index, Here (C, Last, Terminator_Len));
      end if;
      if Entries /= Done then
         Deviate (C, Deviations, Dev_Count, Link_Count, Index, Here (C, Place - Count_Len, Count_Len));
      end if;
      Append (Store, Where, T_Link_List, Image, Ok);
      if not Ok or else not C.Room then
         Result := No_Room;
         return;
      end if;
      Row := Index;
      Stop_At := (if Stop in 0 .. C.Len then Stop else -1);
      Result := Decoded;
   end Try_Place;

   function Library_Place (Pool : Byte_Array; C : Cursor) return Big with
     Pre  => Pool'First = 0 and then Fits (Pool'Length, C.Lo, C.Len) and then C.Len >= Min_Len,
     Post => Library_Place'Result = -1 or else Library_Place'Result in Count_Len .. C.Len
   is
      Name_Len : constant Byte_Value := Byte_At (Pool, C, Name_At);
      Words_At : constant Big := Name_At + 1 + Name_Len + ((1 + Name_Len) mod 2);
      Place    : Big;
   begin
      if (Name_Len mod 2 = 1 or else (Name_At + 1 + Name_Len < C.Len and then Byte_At (Pool, C, Name_At + 1 + Name_Len) = 0))
        and then Words_At + Half + Count_Len <= C.Len
      then
         Place := Words_At + Half + Half * Be16_At (Pool, C, Words_At) + Count_Len;
         if Place <= C.Len then
            return Place;
         end if;
      end if;
      return -1;
   end Library_Place;

   procedure Decode_At
     (Pool       : Byte_Array;
      C          : Cursor;
      Section    : U32;
      Words      : in out Word_Array;
      Texts      : in out Text_Array;
      Store      : in out Byte_Array;
      Where      : in out Region_Map;
      F          : in out Fill;
      Deviations : in out Deviation_Array;
      Dev_Count  : in out Big;
      Row        : out Big;
      Stop_At    : out Big;
      Result     : out Outcome)
   with
     Pre  => Deviations'First = 0 and then Inv (Pool, C, Words, Texts, F) and then C.Len >= Min_Len
       and then Dev_Count in 0 .. Deviations'Length,
     Post => Fits_Out (Words, Texts, F) and then Dev_Count in 0 .. Deviations'Length
   is
      Place : Big;
   begin
      if C.V.Major < Unlibraried then
         Place := Library_Place (Pool, C);
         if Place >= 0 then
            Try_Place (Pool, C, Section, Place, True, Words, Texts, Store, Where, F, Deviations, Dev_Count, Row,
                       Stop_At, Result);
            if Result /= Undecoded then
               return;
            end if;
         end if;
      end if;
      Try_Place (Pool, C, Section, Plain_Entries_At, False, Words, Texts, Store, Where, F, Deviations, Dev_Count, Row,
                 Stop_At, Result);
   end Decode_At;

   procedure Decode
     (Pool       : Byte_Array;
      Lo         : Big;
      Len        : Big;
      Section    : U32;
      Known      : Boolean;
      Version    : U32;
      Words      : in out Word_Array;
      Texts      : in out Text_Array;
      Store      : in out Byte_Array;
      Where      : in out Region_Map;
      F          : in out Fill;
      Deviations : in out Deviation_Array;
      Dev_Count  : in out Big;
      Row        : out Big;
      Stop_At    : out Big;
      Result     : out Outcome)
   is
      C          : constant Cursor :=
        (Lo => Lo, Len => Len, At_Pos => 0, First_Part => 0, Stopped => False, Room => True, Padded => False,
         V => Version_Of (Version));
   begin
      Row := 0;
      Stop_At := -1;
      Result := Undecoded;
      if Len < Min_Len or else not Known or else Len > U32_Last - Lo then
         return;
      end if;
      Decode_At (Pool, C, Section, Words, Texts, Store, Where, F, Deviations, Dev_Count, Row, Stop_At, Result);
   end Decode;

   function Deviation_For (Deviations : Deviation_Array; Rule_Of : Rule; Row : Big) return Big with
     Pre => Deviations'First = 0,
     Post => Deviation_For'Result = -1 or else Deviation_For'Result in Deviations'Range
   is
   begin
      for D in Deviations'Range loop
         if Deviations (D).Rule = Code (Rule_Of) and then Big (Deviations (D).Row) = Row then
            return D;
         end if;
      end loop;
      return -1;
   end Deviation_For;

   procedure Put_Deviation
     (Pool       : Byte_Array;
      Deviations : Deviation_Array;
      Dev        : Big;
      Base       : Big;
      Target     : in out Byte_Array;
      Marks      : in out Extent_Array;
      S          : in out Sink)
   with
     Pre  => Pool'First = 0 and then Deviations'First = 0 and then Sound (S, Marks) and then Dev in Deviations'Range,
     Post => Sound (S, Marks) and then S.Writing = S'Old.Writing and then S.Recording = S'Old.Recording
   is
      Part_At : constant Big := S.Pos;
   begin
      Put_Span (Target, S, Pool, Deviations (Dev).Content);
      Mark (Marks, S, Base, T_Deviation, Dev, Part_At, S.Pos - Part_At);
   end Put_Deviation;

   procedure Put_Texts
     (Pool   : Byte_Array;
      Texts  : Text_Array;
      First  : Big;
      Count  : Big;
      Base   : Big;
      Target : in out Byte_Array;
      Marks  : in out Extent_Array;
      S      : in out Sink)
   with
     Pre  => Pool'First = 0 and then Texts'First = 0 and then Sound (S, Marks) and then First in 0 .. U32_Last
       and then Count in 0 .. U32_Last
       and then First + Count <= Texts'Length,
     Post => Sound (S, Marks) and then S.Writing = S'Old.Writing and then S.Recording = S'Old.Recording
   is
      Text_At : Big;
   begin
      for X in First .. First + Count - 1 loop
         pragma Loop_Invariant (Sound (S, Marks) and then S.Writing = S'Loop_Entry.Writing
                                and then S.Recording = S'Loop_Entry.Recording);
         Text_At := S.Pos;
         Put (Target, S, U8 (Texts (X).Content.Len mod U8_Modulus));
         Put_Span (Target, S, Pool, Texts (X).Content);
         Mark (Marks, S, Base, T_Text, X, Text_At, S.Pos - Text_At);
      end loop;
   end Put_Texts;

   procedure Put_Words
     (Words  : Word_Array;
      First  : Big;
      Count  : Big;
      Base   : Big;
      Target : in out Byte_Array;
      Marks  : in out Extent_Array;
      S      : in out Sink)
   with
     Pre  => Words'First = 0 and then Sound (S, Marks) and then First in 0 .. U32_Last and then Count in 0 .. U32_Last
       and then First + Count <= Words'Length,
     Post => Sound (S, Marks) and then S.Writing = S'Old.Writing and then S.Recording = S'Old.Recording
   is
      Word_At : Big;
   begin
      for X in First .. First + Count - 1 loop
         pragma Loop_Invariant (Sound (S, Marks) and then S.Writing = S'Loop_Entry.Writing
                                and then S.Recording = S'Loop_Entry.Recording);
         Word_At := S.Pos;
         Put_Int (Target, S, Be32, Words (X).Value);
         Mark (Marks, S, Base, T_Word, X, Word_At, S.Pos - Word_At);
      end loop;
   end Put_Words;

   procedure Put_Number (Value : U32; Extent : Big; Target : in out Byte_Array; S : in out Sink) with
     Pre  => S.Pos in 0 .. Pos_Cap and then Extent in 0 .. Word,
     Post => S.Pos in 0 .. Pos_Cap and then S.Mark_Count = S'Old.Mark_Count and then S.Writing = S'Old.Writing
       and then S.Recording = S'Old.Recording
   is
   begin
      for B in reverse 0 .. Extent - 1 loop
         pragma Loop_Invariant (S.Pos in 0 .. Pos_Cap and then S.Mark_Count = S'Loop_Entry.Mark_Count
                                and then S.Writing = S'Loop_Entry.Writing and then S.Recording = S'Loop_Entry.Recording);
         Put (Target, S, U8 ((Value / 2 ** Natural (8 * B)) mod U8_Modulus));
      end loop;
   end Put_Number;

   procedure Put_Body
     (Sl     : Slot;
      Pool   : Byte_Array;
      Words  : Word_Array;
      Texts  : Text_Array;
      Value  : U32;
      Extent : U32;
      Content : Span;
      Gone   : Span;
      Base   : Big;
      Target : in out Byte_Array;
      Marks  : in out Extent_Array;
      S      : in out Sink;
      Stop   : out Boolean)
   with
     Pre  => Pool'First = 0 and then Words'First = 0 and then Texts'First = 0 and then Sound (S, Marks),
     Post => Sound (S, Marks) and then S.Writing = S'Old.Writing and then S.Recording = S'Old.Recording
   is
   begin
      Stop := False;
      case Framing_Of (Sl) is
         when Name | Owners =>
            if Big (Value) + Big (Extent) > Texts'Length then
               S.Ok := False;
               Stop := True;
               return;
            end if;
            Put_Int (Target, S, Be32, Extent + (if Framing_Of (Sl) = Owners then Member_Elements else 0));
            Put_Texts (Pool, Texts, Big (Value), Big (Extent), Base, Target, Marks, S);
         when Path =>
            Put_Int (Target, S, Be32, Value);
            Put_Int (Target, S, Be32, Content.Len);
            Put_Span (Target, S, Pool, Content);
         when Pascal_Padded | Pascal =>
            Put (Target, S, U8 (Content.Len mod U8_Modulus));
            Put_Span (Target, S, Pool, Content);
            if Framing_Of (Sl) = Pascal_Padded and then Content.Len mod 2 = 0 then
               Put (Target, S, 0);
            end if;
         when Counted =>
            Put_Int (Target, S, Be32, Content.Len);
            Put_Span (Target, S, Pool, Content);
         when Fixed =>
            Put_Span (Target, S, Pool, Content);
         when Number =>
            if Extent > Word then
               S.Ok := False;
               Stop := True;
               return;
            end if;
            Put_Number (Value, Big (Extent), Target, S);
         when Many =>
            if Big (Value) + Big (Extent) > Words'Length then
               S.Ok := False;
               Stop := True;
               return;
            end if;
            Put_Int (Target, S, Be32, Extent);
            Put_Words (Words, Big (Value), Big (Extent), Base, Target, Marks, S);
         when Skip =>
            Put_Span (Target, S, Pool, Gone);
      end case;
   end Put_Body;

   procedure Encode_Part
     (K      : Big;
      Start  : Big;
      Pool   : Byte_Array;
      Words  : Word_Array;
      Texts  : Text_Array;
      Store  : Byte_Array;
      Where  : Region_Map;
      Base   : Big;
      Target : in out Byte_Array;
      Marks  : in out Extent_Array;
      S      : in out Sink;
      Stop   : out Boolean)
   with
     Pre  => Pool'First = 0 and then Words'First = 0 and then Texts'First = 0 and then Sound (S, Marks)
       and then K in 0 .. U32_Last and then Start in 0 .. Pos_Cap,
     Post => Sound (S, Marks) and then S.Writing = S'Old.Writing and then S.Recording = S'Old.Recording
   is
      P       : constant Row_Image := Load (Store, Where, T_Link_Part, K);
      Raw     : constant U32 := Int_Get (P, T_Link_Part, Slot_F);
      Sl      : Slot;
      Over    : Big;
      Content : Span;
      Gone    : Span;
      Part_At : Big;
   begin
      Stop := True;
      if Raw > Slot'Pos (Slot'Last) then
         S.Ok := False;
         return;
      end if;
      Sl := Slot'Val (Raw);
      if Int_Get (P, T_Link_Part, Kind_F) /= U32 (Part_Kind'Pos (Kind_Of (Sl))) then
         S.Ok := False;
         return;
      end if;
      if Pad_Of (Sl) /= 0 then
         Over := (S.Pos - Start) mod Pad_Of (Sl);
         if Over /= 0 then
            Put_Zeros (Target, S, Pad_Of (Sl) - Over);
         end if;
      end if;
      Content := Span_Get (P, T_Link_Part, Bytes_F);
      Gone := Span_Get (P, T_Link_Part, Skipped_F);
      if (Framing_Of (Sl) = Skip and then Content.Len /= 0)
        or else (Framing_Of (Sl) /= Skip and then Gone.Len /= 0)
      then
         S.Ok := False;
         return;
      end if;
      Part_At := S.Pos;
      Put_Body (Sl, Pool, Words, Texts, Int_Get (P, T_Link_Part, Value_F), Int_Get (P, T_Link_Part, Extent_F), Content,
                Gone, Base, Target, Marks, S, Stop);
      if Stop then
         return;
      end if;
      Mark (Marks, S, Base, T_Link_Part, K, Part_At, S.Pos - Part_At);
   end Encode_Part;

   procedure Encode_Link
     (L      : Big;
      Start  : Big;
      Pool   : Byte_Array;
      Words  : Word_Array;
      Texts  : Text_Array;
      Store  : Byte_Array;
      Where  : Region_Map;
      Base   : Big;
      Target : in out Byte_Array;
      Marks  : in out Extent_Array;
      S      : in out Sink;
      Stop   : out Boolean)
   with
     Pre  => Pool'First = 0 and then Words'First = 0 and then Texts'First = 0 and then Sound (S, Marks)
       and then L in 0 .. U32_Last and then Start in 0 .. Pos_Cap,
     Post => Sound (S, Marks) and then S.Writing = S'Old.Writing and then S.Recording = S'Old.Recording
   is
      Link    : constant Row_Image := Load (Store, Where, T_Link, L);
      Link_At : constant Big := S.Pos;
      Parts_S : Span;
   begin
      Stop := False;
      Put_Int (Target, S, Be16, Entry_Format);
      Put_Int (Target, S, Be32, Int_Get (Link, T_Link, Link_Kind_F));
      Parts_S := Span_Get (Link, T_Link, Link_Parts_F);
      if Big (Parts_S.First) + Big (Parts_S.Len) > Count (Where, T_Link_Part) then
         S.Ok := False;
         Stop := True;
         return;
      end if;
      for K in Big (Parts_S.First) .. Big (Parts_S.First) + Big (Parts_S.Len) - 1 loop
         pragma Loop_Invariant (Sound (S, Marks) and then S.Writing = S'Loop_Entry.Writing
                                and then S.Recording = S'Loop_Entry.Recording and then not Stop);
         exit when not S.Ok;
         Encode_Part (K, Start, Pool, Words, Texts, Store, Where, Base, Target, Marks, S, Stop);
         if Stop then
            return;
         end if;
      end loop;
      Mark (Marks, S, Base, T_Link, L, Link_At, S.Pos - Link_At);
   end Encode_Link;

   procedure Put_Library
     (List   : Row_Image;
      Pool   : Byte_Array;
      Words  : Word_Array;
      Base   : Big;
      Target : in out Byte_Array;
      Marks  : in out Extent_Array;
      S      : in out Sink)
   with
     Pre  => Pool'First = 0 and then Words'First = 0 and then Sound (S, Marks),
     Post => Sound (S, Marks) and then S.Writing = S'Old.Writing and then S.Recording = S'Old.Recording
   is
      Library     : constant Span := Span_Get (List, T_Link_List, Library_F);
      Writing_0   : constant Boolean := S.Writing;
      Recording_0 : constant Boolean := S.Recording;
   begin
      Put (Target, S, U8 (Library.Len mod U8_Modulus));
      Put_Span (Target, S, Pool, Library);
      if (1 + Library.Len) mod 2 /= 0 then
         Put (Target, S, 0);
      end if;
      Encode_Words16
        (Words, Big (Span_Get (List, T_Link_List, Words_F).First), Big (Span_Get (List, T_Link_List, Words_F).Len),
         Base, Target, Marks, S);
      S.Writing := Writing_0;
      S.Recording := Recording_0;
   end Put_Library;

   procedure Put_Count
     (Row        : Big;
      Links      : U32;
      Pool       : Byte_Array;
      Deviations : Deviation_Array;
      Base       : Big;
      Target     : in out Byte_Array;
      Marks      : in out Extent_Array;
      S          : in out Sink;
      Stop       : out Boolean)
   with
     Pre  => Pool'First = 0 and then Deviations'First = 0 and then Sound (S, Marks),
     Post => Sound (S, Marks) and then S.Writing = S'Old.Writing and then S.Recording = S'Old.Recording
   is
      Dev : constant Big := Deviation_For (Deviations, Link_Count, Row);
   begin
      Stop := False;
      if Dev >= 0 then
         if Deviations (Dev).Content.Len /= Count_Len then
            S.Ok := False;
            Stop := True;
            return;
         end if;
         Put_Deviation (Pool, Deviations, Dev, Base, Target, Marks, S);
      else
         Put_Int (Target, S, Be32, Links);
      end if;
   end Put_Count;

   procedure Encode
     (Row        : Big;
      Pool       : Byte_Array;
      Words      : Word_Array;
      Texts      : Text_Array;
      Store      : Byte_Array;
      Where      : Region_Map;
      Deviations : Deviation_Array;
      Base       : Big;
      Target     : in out Byte_Array;
      Marks      : in out Extent_Array;
      S          : in out Sink)
   is
      Start   : constant Big := S.Pos;
      List    : Row_Image;
      Dev     : Big;
      Links_S : Span;
      Rest    : Span;
      Stop    : Boolean;
      Writing_0   : constant Boolean := S.Writing;
      Recording_0 : constant Boolean := S.Recording;
   begin
      if Row not in 0 .. Count (Where, T_Link_List) - 1 then
         S.Ok := False;
         return;
      end if;
      List := Load (Store, Where, T_Link_List, Row);
      Put_Int (Target, S, Be16, Int_Get (List, T_Link_List, List_Version_F));
      Put_Int (Target, S, Be32, Int_Get (List, T_Link_List, Root_F));
      if Int_Get (List, T_Link_List, Library_Flag_F) /= 0 then
         Put_Library (List, Pool, Words, Base, Target, Marks, S);
      end if;
      Links_S := Span_Get (List, T_Link_List, Links_F);
      Put_Count (Row, Links_S.Len, Pool, Deviations, Base, Target, Marks, S, Stop);
      if Stop then
         return;
      end if;
      if Big (Links_S.First) + Big (Links_S.Len) > Count (Where, T_Link) then
         S.Ok := False;
         return;
      end if;
      for L in Big (Links_S.First) .. Big (Links_S.First) + Big (Links_S.Len) - 1 loop
         pragma Loop_Invariant (Sound (S, Marks) and then S.Writing = Writing_0 and then S.Recording = Recording_0
                                and then not Stop);
         exit when not S.Ok;
         Encode_Link (L, Start, Pool, Words, Texts, Store, Where, Base, Target, Marks, S, Stop);
         if Stop then
            return;
         end if;
      end loop;
      Rest := Span_Get (List, T_Link_List, Rest_F);
      if Rest.Len /= 0 then
         Put_Span (Target, S, Pool, Rest);
      else
         Dev := Deviation_For (Deviations, Link_Terminator, Row);
         if Dev >= 0 then
            Put_Deviation (Pool, Deviations, Dev, Base, Target, Marks, S);
         else
            Put_Int (Target, S, Be16, Terminator);
         end if;
      end if;
   end Encode;

end Lw.Links;
