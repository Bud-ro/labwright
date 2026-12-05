with Lw.Rules;            use Lw.Rules;
with Lw.Declared_Layouts; use Lw.Declared_Layouts;
with Lw.Declared_Write;   use Lw.Declared_Write;
with Lw.Declared_Decode;  use Lw.Declared_Decode;

package body Lw.Links is

   type Part_Kind is (Name_Part, Path_Part, Text_Part, Number_Part, Words_Part, Skip_Part);

   type Framing is (Name, Owners, Path, Pascal_Padded, Pascal, Counted, Number, Many, Skip);

   type Slot is
     (Basic_Name, Basic_Path, Path_Empty_Tail, Basic_Tail, Two_Word, Vi_Reference_Flag, Vi_Reference, Typed_Tail,
      Offsets, Legacy_Offsets, Heap_Path, Sub_Vi_Name, Flag, Fixed_Skip, Name_Slot, Path_Slot, Boolean_Slot,
      String_Slot, Count_Slot, Api_Cache_Head, Api_Cache, Heap_Api_Offsets, File_Tail, Assembly_Path, Assembly_Name,
      Function_Name, Type_Descriptor, Top_Index, Member_Owners, Member_Length, Member_Tag, Member_Name);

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
        when String_Slot => Counted,
        when Two_Word | Vi_Reference_Flag | Flag | Boolean_Slot | Count_Slot | Top_Index | Member_Length
           | Member_Tag => Number,
        when Offsets | Legacy_Offsets | Heap_Api_Offsets => Many,
        when Path_Empty_Tail | Basic_Tail | Vi_Reference | Typed_Tail | Fixed_Skip | Api_Cache_Head | Api_Cache
           | File_Tail | Type_Descriptor => Skip);

   function Kind_Of (S : Slot) return Part_Kind is
     (case Framing_Of (S) is
        when Name | Owners => Name_Part,
        when Path => Path_Part,
        when Pascal_Padded | Pascal | Counted => Text_Part,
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

   function Span_Get (Image : Row_Image; T : Table_Id; Slot_Index : Natural) return Span is
      Ps : constant Place_Desc := Places (T);
   begin
      if Slot_Index < Ps.Count and then Fits (Max_Row, Ps.Items (Slot_Index).Offset, Span_Size) then
         return Get_Span (Image, Ps.Items (Slot_Index).Offset);
      end if;
      return Empty;
   end Span_Get;

   procedure Span_Put (Image : in out Row_Image; T : Table_Id; Slot_Index : Natural; Value : Span) is
      Ps : constant Place_Desc := Places (T);
   begin
      if Slot_Index < Ps.Count and then Fits (Max_Row, Ps.Items (Slot_Index).Offset, Span_Size) then
         Set_Span (Image, Ps.Items (Slot_Index).Offset, Value);
      end if;
   end Span_Put;

   function Int_Get (Image : Row_Image; T : Table_Id; Slot_Index : Natural) return U32 is
      Ps : constant Place_Desc := Places (T);
   begin
      if Slot_Index < Ps.Count and then Readable (Ps.Items (Slot_Index)) then
         return Get (Image, Ps.Items (Slot_Index));
      end if;
      return 0;
   end Int_Get;

   procedure Decode
     (Pool       : Bytes;
      Lo         : Big;
      Len        : Big;
      Section    : U32;
      Known      : Boolean;
      Version    : U32;
      Words      : in out Word_Table;
      Texts      : in out Text_Table;
      Store      : in out Bytes;
      Where      : in out Lw.Words;
      F          : in out Fill;
      Deviations : in out Deviation_Table;
      Dev_Count  : in out Big;
      Row        : out Big;
      Stop_At    : out Big;
      Result     : out Outcome)
   is
      V          : constant Version_Parts := Version_Of (Version);
      At_Pos     : Big := 0;
      Stopped    : Boolean := False;
      Room       : Boolean := True;
      Padded     : Boolean := False;
      First_Part : Big := 0;
      Where_0    : constant Lw.Words := Where with Ghost;

      function Inv return Boolean is
        (At_Pos in 0 .. Len and then Fits_Out (Words, Texts, Store, Where, F) and then Same_Regions (Where_0, Where)
         and then First_Part >= 0)
      with Ghost;

      function Byte_At (K : Big) return Big is (Big (Pool (Lo + K))) with
        Pre => K in 0 .. Len - 1;

      function Be16_At (K : Big) return Big is (Byte_At (K) * 2 ** 8 + Byte_At (K + 1)) with
        Pre => K in 0 .. Len - 2;

      function Be32_At (K : Big) return Big is (Be16_At (K) * 2 ** 16 + Be16_At (K + 2)) with
        Pre => K in 0 .. Len - 4;

      function Need (N : Big) return Boolean is (not Stopped and then N >= 0 and then N <= Len - At_Pos) with
        Pre => At_Pos in 0 .. Len;

      function Here (K : Big; N : Big) return Span is ((First => U32 (Lo + K), Len => U32 (N))) with
        Pre => K >= 0 and then N >= 0 and then K + N <= Len;

      procedure Part (S : Slot; Value : U32; Extent : U32; Content : Span; Skipped : Span) with
        Pre  => Inv,
        Post => Inv and then At_Pos = At_Pos'Old
      is
         Image : Row_Image := Blank;
         Ok    : Boolean;
      begin
         Padded := False;
         Set_Field (Image, T_Link_Part, Kind_F, U32 (Part_Kind'Pos (Kind_Of (S))));
         Set_Field (Image, T_Link_Part, Slot_F, U32 (Slot'Pos (S)));
         Set_Field (Image, T_Link_Part, Value_F, Value);
         Set_Field (Image, T_Link_Part, Extent_F, Extent);
         Span_Put (Image, T_Link_Part, Bytes_F, Content);
         Span_Put (Image, T_Link_Part, Skipped_F, Skipped);
         Append (Store, Where, T_Link_Part, Image, Ok);
         if not Ok then
            Stopped := True;
            Room := False;
         end if;
      end Part;

      procedure Skip (S : Slot; N : Big) with
        Pre  => Inv,
        Post => Inv
      is
         Last  : Big;
         Image : Row_Image;
         Gone  : Span;
      begin
         if not Need (N) then
            Stopped := True;
            return;
         end if;
         if N = 0 then
            return;
         end if;
         Last := Count (Where, T_Link_Part) - 1;
         if not Padded and then Pad_Of (S) = 0 and then Last >= First_Part and then Last >= 0 then
            Image := Load (Store, Where, T_Link_Part, Last);
            Gone := Span_Get (Image, T_Link_Part, Skipped_F);
            if Int_Get (Image, T_Link_Part, Kind_F) = U32 (Part_Kind'Pos (Skip_Part))
              and then Big (Gone.First) + Big (Gone.Len) = Lo + At_Pos and then Big (Gone.Len) + N <= U32_Last
            then
               Gone.Len := Gone.Len + U32 (N);
               Span_Put (Image, T_Link_Part, Skipped_F, Gone);
               Save (Store, Where, T_Link_Part, Last, Image);
               At_Pos := At_Pos + N;
               return;
            end if;
         end if;
         Part (S, 0, 0, Empty, Here (At_Pos, N));
         At_Pos := At_Pos + N;
      end Skip;

      procedure Number (S : Slot; Width : Big; Value : out Big) with
        Pre  => Inv and then Width in 1 .. Word,
        Post => Inv and then Value in 0 .. U32_Last
      is
      begin
         Value := 0;
         if not Need (Width) then
            Stopped := True;
            return;
         end if;
         for K in 0 .. Width - 1 loop
            pragma Loop_Invariant (Value in 0 .. 2 ** (8 * Natural (K)) - 1);
            Value := Value * 2 ** 8 + Byte_At (At_Pos + K);
         end loop;
         Part (S, U32 (Value), U32 (Width), Empty, Empty);
         At_Pos := At_Pos + Width;
      end Number;

      procedure Number (S : Slot; Width : Big) with
        Pre  => Inv and then Width in 1 .. Word,
        Post => Inv
      is
         Ignored : Big;
      begin
         Number (S, Width, Ignored);
      end Number;

      procedure Word_Here (Value : out Big) with
        Pre  => Inv,
        Post => Inv and then Value in 0 .. U32_Last and then At_Pos = At_Pos'Old
      is
      begin
         Value := 0;
         if not Need (Word) then
            Stopped := True;
            return;
         end if;
         Value := Be32_At (At_Pos);
      end Word_Here;

      procedure Pad (Alignment : Big) with
        Pre  => Inv and then Alignment in 1 .. Word,
        Post => Inv
      is
         Over : constant Big := At_Pos mod Alignment;
      begin
         if Over /= 0 then
            if not Need (Alignment - Over) then
               Stopped := True;
               return;
            end if;
            for K in 0 .. Alignment - Over - 1 loop
               if Byte_At (At_Pos + K) /= 0 then
                  Stopped := True;
                  return;
               end if;
            end loop;
            At_Pos := At_Pos + Alignment - Over;
         end if;
         Padded := True;
      end Pad;

      procedure Add_Texts (N : Big) with
        Pre  => Inv,
        Post => Inv
      is
         Image : Row_Image;
         L     : Big;
         R     : Reader := (Lo => Lo, Len => Len, At_Pos => 0, Ok => True, Room => True);
      begin
         for K in 1 .. N loop
            pragma Loop_Invariant (Inv);
            exit when Stopped;
            if not Need (1) then
               Stopped := True;
               return;
            end if;
            L := Byte_At (At_Pos);
            if not Need (1 + L) then
               Stopped := True;
               return;
            end if;
            Image := Blank;
            Set_Span (Image, 0, Here (At_Pos + 1, L));
            Add (T_Text, Image, Words, Texts, Store, Where, F, R);
            if not R.Ok then
               Stopped := True;
               Room := False;
               return;
            end if;
            At_Pos := At_Pos + 1 + L;
         end loop;
      end Add_Texts;

      procedure Qualified_Name (S : Slot) with
        Pre  => Inv,
        Post => Inv
      is
         N     : Big;
         First : constant Big := F.Texts;
      begin
         Word_Here (N);
         if Stopped or else N > Max_Names then
            Stopped := True;
            return;
         end if;
         At_Pos := At_Pos + Word;
         Add_Texts (N);
         if not Stopped then
            Part (S, U32 (First), U32 (N), Empty, Empty);
         end if;
      end Qualified_Name;

      procedure Pascal_Part (S : Slot) with
        Pre  => Inv,
        Post => Inv
      is
         L : Big;
      begin
         if not Need (1) then
            Stopped := True;
            return;
         end if;
         L := Byte_At (At_Pos);
         if not Need (1 + L) then
            Stopped := True;
            return;
         end if;
         Part (S, 0, 0, Here (At_Pos + 1, L), Empty);
         At_Pos := At_Pos + 1 + L;
      end Pascal_Part;

      procedure Member_Name with
        Pre  => Inv,
        Post => Inv
      is
         N     : Big;
         First : constant Big := F.Texts;
         Outer : Big;
      begin
         Word_Here (N);
         if Stopped or else N < Member_Elements or else N > Max_Names then
            Stopped := True;
            return;
         end if;
         At_Pos := At_Pos + Word;
         Add_Texts (N - Member_Elements);
         if Stopped then
            return;
         end if;
         Part (Member_Owners, U32 (First), U32 (N - Member_Elements), Empty, Empty);
         if not Need (1 + Member_Head) then
            Stopped := True;
            return;
         end if;
         Outer := Byte_At (At_Pos);
         if Outer < Member_Head or else Byte_At (At_Pos + Member_Head) /= Outer - Member_Head
           or else not Need (1 + Outer)
         then
            Stopped := True;
            return;
         end if;
         Number (Member_Length, 1);
         Number (Member_Tag, 1);
         Pascal_Part (Member_Name);
      end Member_Name;

      procedure Path_Record (S : Slot) with
        Pre  => Inv,
        Post => Inv
      is
         Stated : Big;
         Magic  : Big;
      begin
         if not Need (Magic_Len + Word) then
            Stopped := True;
            return;
         end if;
         Magic := Be32_At (At_Pos);
         if Magic /= Big (Path_Forms (1)) and then Magic /= Big (Path_Forms (2)) and then Magic /= Big (Path_Forms (3)) then
            Stopped := True;
            return;
         end if;
         Stated := Be32_At (At_Pos + Magic_Len);
         if not Need (Magic_Len + Word + Stated) then
            Stopped := True;
            return;
         end if;
         Part (S, U32 (Magic), 0, Here (At_Pos + Magic_Len + Word, Stated), Empty);
         At_Pos := At_Pos + Magic_Len + Word + Stated;
         if Stated = 0 then
            Skip (Path_Empty_Tail, Empty_Tail);
         end if;
      end Path_Record;

      procedure Pascal_Padded_Part (S : Slot) with
        Pre  => Inv,
        Post => Inv
      is
         L     : Big;
         Total : Big;
      begin
         if not Need (1) then
            Stopped := True;
            return;
         end if;
         L := Byte_At (At_Pos);
         Total := 1 + L + (if L mod 2 = 0 then 1 else 0);
         if not Need (Total) then
            Stopped := True;
            return;
         end if;
         if L mod 2 = 0 and then Byte_At (At_Pos + 1 + L) /= 0 then
            Stopped := True;
            return;
         end if;
         Part (S, 0, 0, Here (At_Pos + 1, L), Empty);
         At_Pos := At_Pos + Total;
      end Pascal_Padded_Part;

      procedure String_Part with
        Pre  => Inv,
        Post => Inv
      is
         N : Big;
      begin
         Word_Here (N);
         if Stopped or else N > Max_String or else not Need (Word + N) then
            Stopped := True;
            return;
         end if;
         Part (String_Slot, 0, 0, Here (At_Pos + Word, N), Empty);
         At_Pos := At_Pos + Word + N;
      end String_Part;

      procedure Two_Word_Part (S : Slot) with
        Pre  => Inv,
        Post => Inv
      is
      begin
         if not Need (Half) then
            Stopped := True;
            return;
         end if;
         Number (S, (if Be16_At (At_Pos) >= Two_Word_Wide then Word else Half));
      end Two_Word_Part;

      procedure Boolean_Part with
        Pre  => Inv,
        Post => Inv
      is
      begin
         Number (Boolean_Slot, (if From (V, 4, 5, 0) then 1 else Half));
      end Boolean_Part;

      procedure Count_Part (N : out Big) with
        Pre  => Inv,
        Post => Inv and then N in 0 .. Max_Names
      is
      begin
         Number (Count_Slot, Word, N);
         if N > Max_Names then
            Stopped := True;
            N := 0;
         end if;
      end Count_Part;

      procedure Offsets_Part (S : Slot) with
        Pre  => Inv,
        Post => Inv
      is
         N     : Big;
         First : constant Big := F.Words;
         Image : Row_Image;
         R     : Reader := (Lo => Lo, Len => Len, At_Pos => 0, Ok => True, Room => True);
      begin
         Word_Here (N);
         if Stopped or else N > Max_Offsets or else not Need (Word + Word * N) then
            Stopped := True;
            return;
         end if;
         for K in 0 .. N - 1 loop
            pragma Loop_Invariant (Inv and then At_Pos = At_Pos'Loop_Entry);
            Image := Blank;
            Set (Image, Word_At (0), U32 (Be32_At (At_Pos + Word + Word * K)));
            Add (T_Word, Image, Words, Texts, Store, Where, F, R);
            if not R.Ok then
               Stopped := True;
               Room := False;
               return;
            end if;
         end loop;
         Part (S, U32 (First), U32 (N), Empty, Empty);
         At_Pos := At_Pos + Word + Word * N;
      end Offsets_Part;

      procedure Basic_Path_Part with
        Pre  => Inv,
        Post => Inv
      is
      begin
         Pad (Half);
         Path_Record (Basic_Path);
         if From (V, 8, 6, 0) then
            Skip (Basic_Tail, Word);
         elsif From (V, 8, 5, 0) then
            Skip (Basic_Tail, 1);
         end if;
      end Basic_Path_Part;

      procedure Basic with
        Pre  => Inv,
        Post => Inv
      is
      begin
         Pad (Word);
         Qualified_Name (Basic_Name);
         Basic_Path_Part;
      end Basic;

      procedure Member_Basic with
        Pre  => Inv,
        Post => Inv
      is
      begin
         Pad (Word);
         Member_Name;
         Basic_Path_Part;
      end Member_Basic;

      procedure Vi_Reference_Part with
        Pre  => Inv,
        Post => Inv
      is
         Flag_Value : Big := Unreferenced;
      begin
         if From (V, 14, 0, 0) then
            Number (Vi_Reference_Flag, 1, Flag_Value);
         end if;
         if Flag_Value /= Unreferenced then
            return;
         end if;
         if From (V, 8, 0, 0) then
            Skip (Vi_Reference, 12);
         end if;
         if From (V, 6, 0, 0) then
            Skip (Vi_Reference, 12);
         end if;
      end Vi_Reference_Part;

      procedure Typed with
        Pre  => Inv,
        Post => Inv
      is
      begin
         if not From (V, 8, 0, 0) then
            Stopped := True;
            return;
         end if;
         Basic;
         Two_Word_Part (Two_Word);
         Vi_Reference_Part;
         if From (V, 12, 0, 0) then
            Skip (Typed_Tail, Word);
         end if;
      end Typed;

      procedure Offset_Save with
        Pre  => Inv,
        Post => Inv
      is
      begin
         Typed;
         if From (V, 8, 2, 0) then
            Offsets_Part (Offsets);
         end if;
      end Offset_Save;

      procedure Heap_To_Vi with
        Pre  => Inv,
        Post => Inv
      is
      begin
         Offset_Save;
         if not From (V, 8, 6, 0) then
            Offsets_Part (Legacy_Offsets);
         end if;
         if From (V, 8, 2, 0) then
            Path_Record (Heap_Path);
         end if;
      end Heap_To_Vi;

      procedure Class_Chain with
        Pre  => Inv,
        Post => Inv
      is
         N, M : Big;
      begin
         Count_Part (N);
         for K in 1 .. N loop
            pragma Loop_Invariant (Inv);
            exit when Stopped;
            Qualified_Name (Name_Slot);
            Path_Record (Path_Slot);
            Count_Part (M);
            for J in 1 .. M loop
               pragma Loop_Invariant (Inv);
               exit when Stopped;
               Qualified_Name (Name_Slot);
               Path_Record (Path_Slot);
            end loop;
         end loop;
      end Class_Chain;

      procedure Api_Cache_Part with
        Pre  => Inv,
        Post => Inv
      is
         N : Big;
      begin
         Pad (Word);
         Skip (Api_Cache_Head, (if From (V, 8, 0, 0) then 8 else Word));
         if not From (V, 8, 0, 4) then
            Skip (Api_Cache, Word);
         end if;
         Skip (Api_Cache, 1);
         if From (V, 8, 1, 0) then
            Skip (Api_Cache, 1);
         end if;
         if From (V, 9, 0, 0) then
            Skip (Api_Cache, 1);
         end if;
         String_Part;
         if V.Major >= 16 then
            Count_Part (N);
            for K in 1 .. N loop
               pragma Loop_Invariant (Inv);
               exit when Stopped;
               Qualified_Name (Name_Slot);
               Path_Record (Path_Slot);
               Skip (Api_Cache, 1);
            end loop;
            Skip (Api_Cache, 1);
         end if;
         if V.Major >= 20 then
            Class_Chain;
         end if;
      end Api_Cache_Part;

      procedure Type_Descriptors with
        Pre  => Inv,
        Post => Inv
      is
         N    : Big;
         Size : Big;
         Top  : Big;
      begin
         Count_Part (N);
         for K in 1 .. N loop
            pragma Loop_Invariant (Inv);
            exit when Stopped;
            if not Need (Half) then
               Stopped := True;
               return;
            end if;
            Size := Be16_At (At_Pos);
            if Size < Word then
               Stopped := True;
               return;
            end if;
            Skip (Type_Descriptor, Size);
         end loop;
         if not Need (Half) then
            Stopped := True;
            return;
         end if;
         Top := Be16_At (At_Pos);
         Two_Word_Part (Top_Index);
         if Top /= 0 then
            Two_Word_Part (Two_Word);
         end if;
      end Type_Descriptors;

      procedure Heap_To_File with
        Pre  => Inv,
        Post => Inv
      is
      begin
         Basic;
         String_Part;
         Pad (Word);
         Skip (File_Tail, Word);
         Offsets_Part (Offsets);
      end Heap_To_File;

      procedure Heap_To_Resource_File with
        Pre  => Inv,
        Post => Inv
      is
         N : Big;
      begin
         Heap_To_File;
         Count_Part (N);
         for K in 1 .. N loop
            pragma Loop_Invariant (Inv);
            exit when Stopped;
            Type_Descriptors;
            Skip (Fixed_Skip, Word);
         end loop;
      end Heap_To_Resource_File;

      procedure Assembly_Path_Part with
        Pre  => Inv,
        Post => Inv
      is
      begin
         if not From (V, 10, 0, 0) then
            return;
         end if;
         Pad (Half);
         Path_Record (Assembly_Path);
      end Assembly_Path_Part;

      procedure Heap_To_Assembly with
        Pre  => Inv,
        Post => Inv
      is
      begin
         Offset_Save;
         if From (V, 8, 5, 0) then
            Assembly_Path_Part;
            return;
         end if;
         Skip (Fixed_Skip, Word);
         for K in 1 .. 4 loop
            pragma Loop_Invariant (Inv);
            Pascal_Part (Assembly_Name);
         end loop;
         Skip (Fixed_Skip, Word);
      end Heap_To_Assembly;

      procedure External_Io (Heap : Boolean) with
        Pre  => Inv,
        Post => Inv
      is
      begin
         Basic;
         String_Part;
         Skip (Fixed_Skip, Word);
         String_Part;
         if Heap then
            Offsets_Part (Offsets);
         end if;
         String_Part;
         Boolean_Part;
      end External_Io;

      procedure Variable (Heap : Boolean) with
        Pre  => Inv,
        Post => Inv
      is
      begin
         Basic;
         for K in 1 .. 3 loop
            pragma Loop_Invariant (Inv);
            String_Part;
         end loop;
         if Heap then
            Offsets_Part (Offsets);
         end if;
         String_Part;
         Skip (Fixed_Skip, Word);
         String_Part;
         Skip (Fixed_Skip, 16);
         String_Part;
         Skip (Fixed_Skip, Word);
      end Variable;

      procedure Heap_Api with
        Pre  => Inv,
        Post => Inv
      is
      begin
         Member_Basic;
         if From (V, 8, 0, 3) then
            Api_Cache_Part;
         end if;
         Pad (Word);
         Offsets_Part (Heap_Api_Offsets);
      end Heap_Api;

      procedure Compile_Symbol with
        Pre  => Inv,
        Post => Inv
      is
      begin
         String_Part;
         String_Part;
         Boolean_Part;
      end Compile_Symbol;

      procedure External_Function with
        Pre  => Inv,
        Post => Inv
      is
      begin
         if not From (V, 8, 0, 3) then
            Offset_Save;
            return;
         end if;
         Basic;
         Offsets_Part (Offsets);
         Pascal_Padded_Part (Function_Name);
         Skip (Fixed_Skip, Half);
         if From (V, 11, 0, 3) then
            Boolean_Part;
         end if;
      end External_Function;

      procedure Entry_Body (Kind : U32) with
        Pre  => Inv,
        Post => Inv
      is
         Flag_Value : Big;
      begin
         if Kind = Kind_Vilb or else Kind = Kind_Ivov then
            Basic;
         elsif Kind = Kind_Iuvi then
            if From (V, 8, 2, 0) then
               Heap_To_Vi;
            else
               Offset_Save;
            end if;
            if From (V, 8, 0, 0) then
               Pascal_Padded_Part (Sub_Vi_Name);
            end if;
         elsif Kind = Kind_Vivi then
            Typed;
            if From (V, 10, 0, 0) then
               Number (Flag, 1, Flag_Value);
               if not Stopped and then Flag_Value /= 0 then
                  Skip (Fixed_Skip, 36);
               end if;
            end if;
         elsif Kind = Kind_Vicc or else Kind = Kind_Vipv or else Kind = Kind_Vipr or else Kind = Kind_Viav then
            Typed;
         elsif Kind = Kind_Bsvr then
            Typed;
            Skip (Fixed_Skip, Word);
         elsif Kind = Kind_Tdcc or else Kind = Kind_Pupv or else Kind = Kind_Svvi then
            Heap_To_Vi;
         elsif Kind = Kind_Xnvi then
            Heap_To_Vi;
            String_Part;
         elsif Kind = Kind_Viiv then
            Typed;
            Qualified_Name (Name_Slot);
            Path_Record (Path_Slot);
            Boolean_Part;
         elsif Kind = Kind_Iuiv then
            Heap_To_Vi;
            Skip (Fixed_Skip, Half);
         elsif Kind = Kind_V2cc then
            Basic;
            Compile_Symbol;
         elsif Kind = Kind_H2cc then
            Offset_Save;
            Compile_Symbol;
         elsif Kind = Kind_Dssv or else Kind = Kind_Dsvr or else Kind = Kind_Dssc or else Kind = Kind_Nscr then
            Offset_Save;
         elsif Kind = Kind_Dsds then
            Offset_Save;
            if From (V, 8, 6, 0) then
               Offsets_Part (Offsets);
            end if;
         elsif Kind = Kind_Dsef or else Kind = Kind_Nexf then
            External_Function;
         elsif Kind = Kind_Xnxi or else Kind = Kind_Xcxi or else Kind = Kind_Hxci then
            Offset_Save;
            if From (V, 8, 6, 0) then
               Skip (Fixed_Skip, 12);
            end if;
         elsif Kind = Kind_Vixn or else Kind = Kind_Vixc then
            if From (V, 8, 0, 0) then
               Basic;
            else
               Offset_Save;
            end if;
            Skip (Fixed_Skip, 12);
         elsif Kind = Kind_Vigv then
            Typed;
            Skip (Fixed_Skip, 36);
         elsif Kind = Kind_Gugv then
            Heap_To_Vi;
            Skip (Fixed_Skip, 38);
         elsif Kind = Kind_Eivr then
            External_Io (False);
         elsif Kind = Kind_Hper then
            External_Io (True);
         elsif Kind = Kind_Fppi or else Kind = Kind_Ddpi or else Kind = Kind_Vrpi or else Kind = Kind_Tcpi
           or else Kind = Kind_Dyom or else Kind = Kind_Pnom or else Kind = Kind_Drpi or else Kind = Kind_Dopi
         then
            Heap_Api;
         elsif Kind = Kind_Vipi or else Kind = Kind_Rvpi then
            Member_Basic;
            Api_Cache_Part;
         elsif Kind = Kind_Rcfl then
            Heap_To_Resource_File;
         elsif Kind = Kind_Axvt or else Kind = Kind_Axdt then
            Offset_Save;
            Skip (Fixed_Skip, 40);
         elsif Kind = Kind_Dnda or else Kind = Kind_Dncl then
            Heap_To_Assembly;
         elsif Kind = Kind_Dnva or else Kind = Kind_Dnvc then
            Basic;
            Assembly_Path_Part;
         elsif Kind = Kind_Vivr then
            Variable (False);
         elsif Kind = Kind_Hpvr then
            Variable (True);
         else
            Stopped := True;
         end if;
      end Entry_Body;

      type Marks_Of is record
         Links : Big;
         Parts : Big;
         Texts : Big;
         Words : Big;
      end record;

      function Mark_Now return Marks_Of is
        ((Links => Count (Where, T_Link), Parts => Count (Where, T_Link_Part), Texts => F.Texts, Words => F.Words))
      with Pre => Inv;

      procedure Restore (M : Marks_Of) with
        Pre  => Inv,
        Post => Inv
      is
      begin
         if M.Links in 0 .. Count (Where, T_Link) then
            Truncate (Store'Length, Where, T_Link, M.Links);
         end if;
         if M.Parts in 0 .. Count (Where, T_Link_Part) then
            Truncate (Store'Length, Where, T_Link_Part, M.Parts);
         end if;
         if M.Texts in 0 .. F.Texts then
            F.Texts := M.Texts;
         end if;
         if M.Words in 0 .. F.Words then
            F.Words := M.Words;
         end if;
      end Restore;

      procedure One (Last : Big) with
        Pre  => Inv and then Last in 0 .. Len,
        Post => Inv
      is
         Kind   : U32;
         Parts  : Big;
         Image  : Row_Image := Blank;
         Ok     : Boolean;
      begin
         if Last - At_Pos < Entry_Head or else At_Pos > Last or else not Need (Entry_Head) then
            Stopped := True;
            return;
         end if;
         if Be16_At (At_Pos) /= Entry_Format then
            Stopped := True;
            return;
         end if;
         Kind := U32 (Be32_At (At_Pos + Half));
         At_Pos := At_Pos + Entry_Head;
         Parts := Count (Where, T_Link_Part);
         First_Part := Parts;
         Padded := False;
         Entry_Body (Kind);
         if Stopped or else At_Pos > Last then
            Stopped := True;
            return;
         end if;
         Set_Field (Image, T_Link, Link_Kind_F, Kind);
         Set (Image, Word_At (Places (T_Link).Items (Link_Parts_F).Offset), U32 (Parts));
         Set (Image, Word_At (Places (T_Link).Items (Link_Parts_F).Offset + Word_Size),
              U32 (Count (Where, T_Link_Part) - Parts));
         Append (Store, Where, T_Link, Image, Ok);
         if not Ok then
            Stopped := True;
            Room := False;
         end if;
      end One;

      procedure Walk (Entries : Big; Start : Big; Done : out Big; Stop : out Big; Found : out Boolean) with
        Pre  => Inv and then Start in 0 .. Len and then Len >= Terminator_Len,
        Post => Inv and then Done in 0 .. Max_Entries
      is
         Last      : constant Big := Len - Terminator_Len;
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
         At_Pos := Start;
         Last_Mark := Mark_Now;
         for K in 1 .. Entries loop
            pragma Loop_Invariant (Inv and then Done in 0 .. K - 1 and then Room);
            Entry_At := At_Pos;
            M := Mark_Now;
            One (Last);
            if Stopped then
               if not Room then
                  return;
               end if;
               Stopped := False;
               Restore (M);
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
         if At_Pos = Last then
            Found := True;
            return;
         end if;
         if Done <= 1 then
            return;
         end if;
         Restore (Last_Mark);
         Done := Done - 1;
         Stop := Last_At;
         Found := True;
      end Walk;

      procedure Deviate (Rule_Of : Rule; Index : Big; Content : Span) with
        Pre  => Dev_Count in 0 .. Deviations'Length,
        Post => Dev_Count in 0 .. Deviations'Length
      is
      begin
         if Dev_Count >= Deviations'Length or else Index not in 0 .. U32_Last then
            Room := False;
            return;
         end if;
         Deviations (Dev_Count) :=
           (Rule => Code (Rule_Of), Table => Code (T_Link_List), Row => U32 (Index), Content => Content);
         Dev_Count := Dev_Count + 1;
      end Deviate;

      Name_Len   : Big;
      Places_At  : array (1 .. 2) of Big := [0, 0];
      Library_At : array (1 .. 2) of Boolean := [False, False];
      N_Places   : Natural := 0;
      Words_At   : Big;
      Entries    : Big;
      Done       : Big;
      Stop       : Big;
      Found      : Boolean;
      M          : Marks_Of;
      Image      : Row_Image;
      Links_0    : Big;
      Words_0    : Big;
      Wn         : Big;
      Elem       : Row_Image;
      R          : Reader := (Lo => Lo, Len => Len, At_Pos => 0, Ok => True, Room => True);
      Ok         : Boolean;
      Index      : Big;
      Last       : Big;
   begin
      Row := 0;
      Stop_At := -1;
      Result := Undecoded;
      if Len < Min_Len or else not Known then
         return;
      end if;
      Name_Len := Byte_At (Name_At);
      if V.Major < Unlibraried then
         Words_At := Name_At + 1 + Name_Len + ((1 + Name_Len) mod 2);
         if (Name_Len mod 2 = 1 or else (Name_At + 1 + Name_Len < Len and then Byte_At (Name_At + 1 + Name_Len) = 0))
           and then Words_At + Half + Count_Len <= Len
         then
            N_Places := 1;
            Places_At (1) := Words_At + Half + Half * Be16_At (Words_At) + Count_Len;
            Library_At (1) := True;
         end if;
      end if;
      N_Places := N_Places + 1;
      Places_At (N_Places) := Plain_Entries_At;
      for P in 1 .. N_Places loop
         pragma Loop_Invariant (Inv and then Dev_Count in 0 .. Deviations'Length);
         if Places_At (P) <= Len and then Places_At (P) >= Count_Len then
            M := Mark_Now;
            Entries := Be32_At (Places_At (P) - Count_Len);
            Links_0 := Count (Where, T_Link);
            Padded := False;
            First_Part := 0;
            Walk (Entries, Places_At (P), Done, Stop, Found);
            if not Room then
               Result := No_Room;
               return;
            end if;
            if not Found then
               Restore (M);
               Stopped := False;
            else
               Image := Blank;
               Set_Field (Image, T_Link_List, Section_Slot, Section);
               Set_Field (Image, T_Link_List, List_Version_F, U32 (Be16_At (0)));
               Set_Field (Image, T_Link_List, Library_Flag_F, (if Library_At (P) then 1 else 0));
               Set_Field (Image, T_Link_List, Root_F, U32 (Be32_At (Root_At)));
               Words_0 := F.Words;
               if Library_At (P) then
                  Span_Put (Image, T_Link_List, Library_F, Here (Name_At + 1, Name_Len));
                  Words_At := Name_At + 1 + Name_Len + ((1 + Name_Len) mod 2);
                  Wn := Be16_At (Words_At);
                  for K in 0 .. Wn - 1 loop
                     pragma Loop_Invariant (Inv and then Dev_Count in 0 .. Deviations'Length);
                     exit when not R.Ok;
                     Elem := Blank;
                     Set (Elem, Word_At (0), U32 (Be16_At (Words_At + Half + Half * K)));
                     Add (T_Word, Elem, Words, Texts, Store, Where, F, R);
                  end loop;
                  if not R.Ok then
                     Result := No_Room;
                     return;
                  end if;
               end if;
               Span_Put (Image, T_Link_List, Words_F, (First => U32 (Words_0), Len => U32 (F.Words - Words_0)));
               Span_Put (Image, T_Link_List, Links_F, (First => U32 (Links_0), Len => U32 (Done)));
               Index := Count (Where, T_Link_List);
               if Stop >= 0 then
                  Span_Put (Image, T_Link_List, Rest_F, Here (Stop, Len - Stop));
               else
                  Last := Len - Terminator_Len;
                  if Be16_At (Last) /= Terminator then
                     Deviate (Link_Terminator, Index, Here (Last, Terminator_Len));
                  end if;
               end if;
               if Entries /= Done then
                  Deviate (Link_Count, Index, Here (Places_At (P) - Count_Len, Count_Len));
               end if;
               Append (Store, Where, T_Link_List, Image, Ok);
               if not Ok or else not Room then
                  Result := No_Room;
                  return;
               end if;
               Row := Index;
               Stop_At := Stop;
               Result := Decoded;
               return;
            end if;
         end if;
      end loop;
   end Decode;

   function Deviation_For (Deviations : Deviation_Table; Rule_Of : Rule; Row : Big) return Big is
   begin
      for D in Deviations'Range loop
         if Deviations (D).Rule = Code (Rule_Of) and then Big (Deviations (D).Row) = Row then
            return D;
         end if;
      end loop;
      return -1;
   end Deviation_For;

   procedure Encode
     (Row        : Big;
      Pool       : Bytes;
      Words      : Word_Table;
      Texts      : Text_Table;
      Store      : Bytes;
      Where      : Lw.Words;
      Deviations : Deviation_Table;
      Base       : Big;
      Target     : in out Bytes;
      Marks      : in out Extent_Table;
      S          : in out Sink)
   is
      Start   : constant Big := S.Pos;
      List    : Row_Image;
      Library : Span;
      Dev     : Big;
      Links_S : Span;
      Link    : Row_Image;
      Parts_S : Span;
      P       : Row_Image;
      Part_At : Big;
      Link_At : Big;
      Raw     : U32;
      Sl      : Slot;
      Value   : U32;
      Extent  : U32;
      Content : Span;
      Gone    : Span;
      Text_At : Big;
      Over    : Big;
      Rest    : Span;
   begin
      if Row not in 0 .. Count (Where, T_Link_List) - 1 then
         S.Ok := False;
         return;
      end if;
      List := Load (Store, Where, T_Link_List, Row);
      Put_Int (Target, S, Be16, Int_Get (List, T_Link_List, List_Version_F));
      Put_Int (Target, S, Be32, Int_Get (List, T_Link_List, Root_F));
      if Int_Get (List, T_Link_List, Library_Flag_F) /= 0 then
         Library := Span_Get (List, T_Link_List, Library_F);
         Put (Target, S, U8 (Library.Len mod U8_Modulus));
         Put_Span (Target, S, Pool, Library);
         if (1 + Library.Len) mod 2 /= 0 then
            Put (Target, S, 0);
         end if;
         Encode_Words16
           (Words, Big (Span_Get (List, T_Link_List, Words_F).First), Big (Span_Get (List, T_Link_List, Words_F).Len),
            Base, Target, Marks, S);
      end if;
      Links_S := Span_Get (List, T_Link_List, Links_F);
      Dev := Deviation_For (Deviations, Link_Count, Row);
      if Dev >= 0 then
         if Deviations (Dev).Content.Len /= Count_Len then
            S.Ok := False;
            return;
         end if;
         Part_At := S.Pos;
         Put_Span (Target, S, Pool, Deviations (Dev).Content);
         Mark (Marks, S, Base, T_Deviation, Dev, Part_At, S.Pos - Part_At);
      else
         Put_Int (Target, S, Be32, Links_S.Len);
      end if;
      if Big (Links_S.First) + Big (Links_S.Len) > Count (Where, T_Link) then
         S.Ok := False;
         return;
      end if;
      for L in Big (Links_S.First) .. Big (Links_S.First) + Big (Links_S.Len) - 1 loop
         pragma Loop_Invariant (Sound (S, Marks) and then S.Writing = S'Loop_Entry.Writing
                                and then S.Recording = S'Loop_Entry.Recording);
         exit when not S.Ok;
         Link := Load (Store, Where, T_Link, L);
         Link_At := S.Pos;
         Put_Int (Target, S, Be16, Entry_Format);
         Put_Int (Target, S, Be32, Int_Get (Link, T_Link, Link_Kind_F));
         Parts_S := Span_Get (Link, T_Link, Link_Parts_F);
         if Big (Parts_S.First) + Big (Parts_S.Len) > Count (Where, T_Link_Part) then
            S.Ok := False;
            return;
         end if;
         for K in Big (Parts_S.First) .. Big (Parts_S.First) + Big (Parts_S.Len) - 1 loop
            pragma Loop_Invariant (Sound (S, Marks) and then S.Writing = S'Loop_Entry.Writing
                                   and then S.Recording = S'Loop_Entry.Recording);
            exit when not S.Ok;
            P := Load (Store, Where, T_Link_Part, K);
            Raw := Int_Get (P, T_Link_Part, Slot_F);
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
            Value := Int_Get (P, T_Link_Part, Value_F);
            Extent := Int_Get (P, T_Link_Part, Extent_F);
            Content := Span_Get (P, T_Link_Part, Bytes_F);
            Gone := Span_Get (P, T_Link_Part, Skipped_F);
            if (Framing_Of (Sl) = Skip and then Content.Len /= 0)
              or else (Framing_Of (Sl) /= Skip and then Gone.Len /= 0)
            then
               S.Ok := False;
               return;
            end if;
            Part_At := S.Pos;
            case Framing_Of (Sl) is
               when Name | Owners =>
                  if Big (Value) + Big (Extent) > Texts'Length then
                     S.Ok := False;
                     return;
                  end if;
                  Put_Int (Target, S, Be32, Extent + (if Framing_Of (Sl) = Owners then Member_Elements else 0));
                  for X in Big (Value) .. Big (Value) + Big (Extent) - 1 loop
                     pragma Loop_Invariant (Sound (S, Marks) and then S.Writing = S'Loop_Entry.Writing
                                            and then S.Recording = S'Loop_Entry.Recording);
                     Text_At := S.Pos;
                     Put (Target, S, U8 (Texts (X).Content.Len mod U8_Modulus));
                     Put_Span (Target, S, Pool, Texts (X).Content);
                     Mark (Marks, S, Base, T_Text, X, Text_At, S.Pos - Text_At);
                  end loop;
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
               when Number =>
                  if Extent > Word then
                     S.Ok := False;
                     return;
                  end if;
                  for B in reverse 0 .. Big (Extent) - 1 loop
                     pragma Loop_Invariant (Sound (S, Marks) and then S.Writing = S'Loop_Entry.Writing
                                            and then S.Recording = S'Loop_Entry.Recording);
                     Put (Target, S, U8 ((Value / 2 ** Natural (8 * B)) mod U8_Modulus));
                  end loop;
               when Many =>
                  if Big (Value) + Big (Extent) > Words'Length then
                     S.Ok := False;
                     return;
                  end if;
                  Put_Int (Target, S, Be32, Extent);
                  for X in Big (Value) .. Big (Value) + Big (Extent) - 1 loop
                     pragma Loop_Invariant (Sound (S, Marks) and then S.Writing = S'Loop_Entry.Writing
                                            and then S.Recording = S'Loop_Entry.Recording);
                     Text_At := S.Pos;
                     Put_Int (Target, S, Be32, Words (X).Value);
                     Mark (Marks, S, Base, T_Word, X, Text_At, S.Pos - Text_At);
                  end loop;
               when Skip =>
                  Put_Span (Target, S, Pool, Gone);
            end case;
            Mark (Marks, S, Base, T_Link_Part, K, Part_At, S.Pos - Part_At);
         end loop;
         Mark (Marks, S, Base, T_Link, L, Link_At, S.Pos - Link_At);
      end loop;
      Rest := Span_Get (List, T_Link_List, Rest_F);
      if Rest.Len /= 0 then
         Put_Span (Target, S, Pool, Rest);
      else
         Dev := Deviation_For (Deviations, Link_Terminator, Row);
         if Dev >= 0 then
            Part_At := S.Pos;
            Put_Span (Target, S, Pool, Deviations (Dev).Content);
            Mark (Marks, S, Base, T_Deviation, Dev, Part_At, S.Pos - Part_At);
         else
            Put_Int (Target, S, Be16, Terminator);
         end if;
      end if;
   end Encode;

end Lw.Links;
