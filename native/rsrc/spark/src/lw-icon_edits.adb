with Lw.Octets;     use Lw.Octets;
with Lw.Row_Places; use Lw.Row_Places;

package body Lw.Icon_Edits is

   Word_Len         : constant := 4;
   Half_Len         : constant := 2;
   Carriage_Return  : constant U8 := 16#0d#;
   First_Printable  : constant U8 := 16#20#;
   Last_Printable   : constant U8 := 16#7e#;
   Class_Levels     : constant := 1;
   Name_Align       : constant := 4;
   Version_Halves   : constant := 4;
   Path_Magic       : constant U32 := 16#5054_4830#;
   Trailer_Texts    : constant := 4;
   Trailer_Words    : constant := 4;
   Trailer_Bytes    : constant := 5;
   Instruction_Head : constant := 6;
   Pixmap_Head      : constant := 24;
   Pixmap_Opcode    : constant := 16#1d#;
   Masked_Opcode    : constant := 16#28#;
   Byte_Limit       : constant := 255;

   type Picture_Form is (Other_Picture, Pixmap_Picture, Masked_Picture);

   Edit_Version_Slot   : constant := 0;
   Edit_Class_Slot     : constant := 1;
   Edit_Unknown0_Slot  : constant := 6;
   Edit_Unknown2_Slot  : constant := 7;
   Edit_Path_Type_Slot : constant := 8;
   Edit_Path_Slot      : constant := 9;
   Edit_Composite_Slot : constant := 10;
   Edit_Layers_Slot    : constant := 11;
   Edit_Texts_Slot     : constant := 12;
   Edit_Words_Slot     : constant := 13;
   Edit_Font_Slot      : constant := 14;
   Edit_Bytes_Slot     : constant := 15;

   Layer_Class_Slot     : constant := 0;
   Layer_Unknown0_Slot  : constant := 5;
   Layer_Unknown4_Slot  : constant := 6;
   Layer_Name_Slot      : constant := 7;
   Layer_End0_Slot      : constant := 8;
   Layer_End1_Slot      : constant := 9;
   Layer_End2_Slot      : constant := 10;
   Layer_Form_Slot      : constant := 11;
   Layer_Top_Slot       : constant := 12;
   Layer_Depth_Slot     : constant := 16;
   Layer_Unknown28_Slot : constant := 17;
   Layer_Unknown20_Slot : constant := 18;
   Layer_Unknown24_Slot : constant := 19;
   Layer_Pixels_Slot    : constant := 20;
   Layer_Mask_Slot      : constant := 21;
   Layer_Picture_Slot   : constant := 22;

   Rect_Halves : constant := 4;

   type Cursor is record
      At_Pos : Big;
      Stop   : Big;
      Ok     : Boolean;
   end record;

   function Valid (Data : Byte_Array; R : Cursor) return Boolean is
     (Data'First = 0 and then R.Stop in 0 .. Data'Length and then R.At_Pos in 0 .. R.Stop);

   procedure Set_Field (Image : in out Row_Image; T : Table_Id; Slot : Natural; Value : U32) with
     Global => null
   is
      Ps : constant Place_Desc := Places (T);
   begin
      if Slot < Ps.Count and then Readable (Ps.Items (Slot)) then
         Set (Image, Ps.Items (Slot), Value);
      end if;
   end Set_Field;

   procedure Set_Span_Field (Image : in out Row_Image; T : Table_Id; Slot : Natural; Value : Span) with
     Global => null
   is
      Ps : constant Place_Desc := Places (T);
   begin
      if Slot < Ps.Count and then Fits (Max_Row, Ps.Items (Slot).Offset, Span_Size) then
         Set_Span (Image, Ps.Items (Slot).Offset, Value);
      end if;
   end Set_Span_Field;

   function Field_Of (Image : Row_Image; T : Table_Id; Slot : Natural) return U32 with
     Global => null
   is
      Ps : constant Place_Desc := Places (T);
   begin
      if Slot < Ps.Count and then Readable (Ps.Items (Slot)) then
         return Get (Image, Ps.Items (Slot));
      end if;
      return 0;
   end Field_Of;

   function Span_Of (Image : Row_Image; T : Table_Id; Slot : Natural) return Span with
     Global => null
   is
      Ps : constant Place_Desc := Places (T);
   begin
      if Slot < Ps.Count and then Fits (Max_Row, Ps.Items (Slot).Offset, Span_Size) then
         return Get_Span (Image, Ps.Items (Slot).Offset);
      end if;
      return Empty;
   end Span_Of;

   procedure Get_Byte (Data : Byte_Array; R : in out Cursor; Value : out U32) with
     Pre  => Valid (Data, R),
     Post => Valid (Data, R) and then R.Stop = R'Old.Stop and then R.At_Pos >= R'Old.At_Pos and then Value <= Byte_Limit
       and then (if Value /= 0 then R.At_Pos = R'Old.At_Pos + 1)
   is
   begin
      Value := 0;
      if not R.Ok or else R.At_Pos >= R.Stop then
         R.Ok := False;
         return;
      end if;
      Value := U32 (Data (R.At_Pos));
      R.At_Pos := R.At_Pos + 1;
   end Get_Byte;

   procedure Get_Half (Data : Byte_Array; R : in out Cursor; Value : out U32) with
     Pre  => Valid (Data, R),
     Post => Valid (Data, R) and then R.Stop = R'Old.Stop and then R.At_Pos >= R'Old.At_Pos
   is
   begin
      Value := 0;
      if not R.Ok or else R.At_Pos > R.Stop - Half_Len then
         R.Ok := False;
         return;
      end if;
      Value := U32 (Be16 (Data, R.At_Pos));
      R.At_Pos := R.At_Pos + Half_Len;
   end Get_Half;

   procedure Get_Word (Data : Byte_Array; R : in out Cursor; Value : out U32) with
     Pre  => Valid (Data, R),
     Post => Valid (Data, R) and then R.Stop = R'Old.Stop and then R.At_Pos >= R'Old.At_Pos
   is
   begin
      Value := 0;
      if not R.Ok or else R.At_Pos > R.Stop - Word_Len then
         R.Ok := False;
         return;
      end if;
      Value := Be32 (Data, R.At_Pos);
      R.At_Pos := R.At_Pos + Word_Len;
   end Get_Word;

   procedure Get_Span (Data : Byte_Array; Base : Length; R : in out Cursor; N : Big; Value : out Span) with
     Pre  => Valid (Data, R) and then Data'Length <= U32_Last - Base,
     Post => Valid (Data, R) and then R.Stop = R'Old.Stop and then R.At_Pos >= R'Old.At_Pos
   is
   begin
      Value := Empty;
      if not R.Ok or else N < 0 or else N > R.Stop - R.At_Pos then
         R.Ok := False;
         return;
      end if;
      Value := (First => U32 (Base + R.At_Pos), Len => U32 (N));
      R.At_Pos := R.At_Pos + N;
   end Get_Span;

   procedure Get_Counted (Data : Byte_Array; Base : Length; R : in out Cursor; Value : out Span) with
     Pre  => Valid (Data, R) and then Data'Length <= U32_Last - Base,
     Post => Valid (Data, R) and then R.Stop = R'Old.Stop and then R.At_Pos >= R'Old.At_Pos
   is
      N : U32;
   begin
      Get_Word (Data, R, N);
      Get_Span (Data, Base, R, Big (N), Value);
   end Get_Counted;

   procedure Add_Text (Texts : in out Text_Array; Text_Count : in out Length; Value : Span; Ok : in out Boolean) with
     Pre  => Texts'First = 0 and then Text_Count <= Texts'Length,
     Post => Text_Count <= Texts'Length and then Text_Count >= Text_Count'Old
   is
   begin
      if not Ok or else Text_Count >= Texts'Length then
         Ok := False;
         return;
      end if;
      Texts (Text_Count) := (Content => Value);
      Text_Count := Text_Count + 1;
   end Add_Text;

   procedure Add_Word (Words : in out Word_Array; Word_Count : in out Length; Value : U32; Ok : in out Boolean) with
     Pre  => Words'First = 0 and then Word_Count <= Words'Length,
     Post => Word_Count <= Words'Length and then Word_Count >= Word_Count'Old
   is
   begin
      if not Ok or else Word_Count >= Words'Length then
         Ok := False;
         return;
      end if;
      Words (Word_Count) := (Value => Value);
      Word_Count := Word_Count + 1;
   end Add_Word;

   procedure Class
     (Data       : Byte_Array;
      Base       : Length;
      R          : in out Cursor;
      Texts      : in out Text_Array;
      Text_Count : in out Length;
      Image      : in out Row_Image;
      T          : Table_Id;
      Slot       : Natural;
      Data_End   : out Big)
   with
     Pre  => Valid (Data, R) and then Data'Length <= U32_Last - Base and then Texts'First = 0
       and then Text_Count <= Texts'Length and then Slot <= Natural'Last - Version_Halves,
     Post => Valid (Data, R) and then R.Stop = R'Old.Stop and then Text_Count <= Texts'Length
       and then Data_End <= R.Stop and then (if R.Ok then Data_End >= R.At_Pos)
   is
      Start : constant Big := R.At_Pos;
      First : constant Length := Text_Count;
      Value : U32;
      Total : U32;
      Names : Big;
      Part  : Span;
      Zero  : U32;
   begin
      Data_End := R.At_Pos;
      Get_Word (Data, R, Value);
      R.Ok := R.Ok and then Value = Class_Levels;
      Get_Byte (Data, R, Total);
      Names := R.At_Pos;
      while R.Ok and then R.At_Pos < R.Stop loop
         pragma Loop_Invariant (Valid (Data, R) and then R.Stop = R'Loop_Entry.Stop and then Text_Count <= Texts'Length
                                and then Names <= R.At_Pos and then First <= Text_Count);
         pragma Loop_Variant (Increases => R.At_Pos);
         Get_Byte (Data, R, Value);
         exit when Value = 0;
         Get_Span (Data, Base, R, Big (Value), Part);
         Add_Text (Texts, Text_Count, Part, R.Ok);
      end loop;
      R.Ok := R.Ok and then R.At_Pos - Names = Big (Total) and then Text_Count > First;
      for K in 1 .. Name_Align - 1 loop
         pragma Loop_Invariant (Valid (Data, R) and then R.Stop = R'Loop_Entry.Stop and then Text_Count <= Texts'Length
                                and then First <= Text_Count);
         exit when (R.At_Pos - Start) mod Name_Align = 0;
         Get_Byte (Data, R, Zero);
         R.Ok := R.Ok and then Zero = 0;
      end loop;
      for K in 1 .. Version_Halves loop
         pragma Loop_Invariant (Valid (Data, R) and then R.Stop = R'Loop_Entry.Stop and then Text_Count <= Texts'Length
                                and then First <= Text_Count);
         Get_Half (Data, R, Value);
         Set_Field (Image, T, Slot + K, Value);
      end loop;
      Get_Word (Data, R, Value);
      if not R.Ok or else Big (Value) > R.Stop - R.At_Pos then
         R.Ok := False;
         return;
      end if;
      Set_Span_Field (Image, T, Slot, (First => U32 (First), Len => U32 (Text_Count - First)));
      Data_End := R.At_Pos + Big (Value);
   end Class;

   procedure Picture
     (Data : Byte_Array; Base : Length; From : Big; Stop : Big; Image : in out Row_Image)
   with
     Pre => Data'First = 0 and then From in 0 .. Stop and then Stop <= Data'Length and then Data'Length <= U32_Last - Base
   is
      Len   : constant Big := Stop - From;
      Op    : U16;
      Body_Len : U32;
      Pixels : U32;
      Form  : Picture_Form := Other_Picture;
   begin
      if Len >= Instruction_Head + Pixmap_Head then
         Op := Be16 (Data, From);
         Body_Len := Be32 (Data, From + Half_Len);
         Pixels := Be32 (Data, From + Instruction_Head);
         if Op = Pixmap_Opcode then
            Form := Pixmap_Picture;
         elsif Op = Masked_Opcode then
            Form := Masked_Picture;
         end if;
         if Form /= Other_Picture and then Big (Body_Len) = Len - Instruction_Head
           and then Big (Pixels) <= Len - Instruction_Head - Pixmap_Head
           and then (Form = Masked_Picture or else Big (Pixels) = Len - Instruction_Head - Pixmap_Head)
         then
            Set_Field (Image, T_Icon_Layer, Layer_Form_Slot, U32 (Picture_Form'Pos (Form)));
            for K in 0 .. Rect_Halves - 1 loop
               Set_Field
                 (Image, T_Icon_Layer, Layer_Top_Slot + K,
                  U32 (Be16 (Data, From + Instruction_Head + Word_Len + Half_Len * Big (K))));
            end loop;
            Set_Field (Image, T_Icon_Layer, Layer_Depth_Slot, U32 (Be16 (Data, From + 18)));
            Set_Field (Image, T_Icon_Layer, Layer_Unknown20_Slot, Be32 (Data, From + 20));
            Set_Field (Image, T_Icon_Layer, Layer_Unknown24_Slot, Be32 (Data, From + 24));
            Set_Field (Image, T_Icon_Layer, Layer_Unknown28_Slot, U32 (Be16 (Data, From + 28)));
            Set_Span_Field
              (Image, T_Icon_Layer, Layer_Pixels_Slot,
               (First => U32 (Base + From + Instruction_Head + Pixmap_Head), Len => Pixels));
            Set_Span_Field
              (Image, T_Icon_Layer, Layer_Mask_Slot,
               (First => U32 (Base + From + Instruction_Head + Pixmap_Head + Big (Pixels)),
                Len   => U32 (Len - Instruction_Head - Pixmap_Head - Big (Pixels))));
            return;
         end if;
      end if;
      Set_Field (Image, T_Icon_Layer, Layer_Form_Slot, U32 (Picture_Form'Pos (Other_Picture)));
      Set_Span_Field (Image, T_Icon_Layer, Layer_Picture_Slot, (First => U32 (Base + From), Len => U32 (Len)));
   end Picture;

   procedure Layer
     (Data       : Byte_Array;
      Base       : Length;
      R          : in out Cursor;
      Texts      : in out Text_Array;
      Text_Count : in out Length;
      Store      : in out Byte_Array;
      Where      : in out Region_Map;
      Room       : in out Boolean)
   with
     Pre  => Valid (Data, R) and then Data'Length <= U32_Last - Base and then Texts'First = 0
       and then Text_Count <= Texts'Length,
     Post => Valid (Data, R) and then R.Stop = R'Old.Stop and then Text_Count <= Texts'Length
       and then (for all U in Stored => (if U /= T_Icon_Layer then Where (U) = Where'Old (U)))
       and then Count (Where, T_Icon_Layer) >= Count (Where'Old, T_Icon_Layer)
   is
      Image    : Row_Image := Blank;
      Data_End : Big;
      Q        : Cursor;
      Value    : U32;
      Len      : U32;
      Name     : Span;
      Added    : Boolean;
   begin
      Class (Data, Base, R, Texts, Text_Count, Image, T_Icon_Layer, Layer_Class_Slot, Data_End);
      if not R.Ok then
         return;
      end if;
      Q := (At_Pos => R.At_Pos, Stop => Data_End, Ok => True);
      Get_Word (Data, Q, Value);
      Set_Field (Image, T_Icon_Layer, Layer_Unknown0_Slot, Value);
      Get_Word (Data, Q, Value);
      Set_Field (Image, T_Icon_Layer, Layer_Unknown4_Slot, Value);
      Get_Word (Data, Q, Len);
      if not Q.Ok or else Big (Len) > Q.Stop - Q.At_Pos then
         R.Ok := False;
         return;
      end if;
      Picture (Data, Base, Q.At_Pos, Q.At_Pos + Big (Len), Image);
      Q.At_Pos := Q.At_Pos + Big (Len);
      Get_Counted (Data, Base, Q, Name);
      Set_Span_Field (Image, T_Icon_Layer, Layer_Name_Slot, Name);
      Get_Byte (Data, Q, Value);
      Set_Field (Image, T_Icon_Layer, Layer_End0_Slot, Value);
      Get_Byte (Data, Q, Value);
      Set_Field (Image, T_Icon_Layer, Layer_End1_Slot, Value);
      Get_Half (Data, Q, Value);
      Set_Field (Image, T_Icon_Layer, Layer_End2_Slot, Value);
      if not Q.Ok or else Q.At_Pos /= Data_End then
         R.Ok := False;
         return;
      end if;
      Append (Store, Where, T_Icon_Layer, Image, Added);
      if not Added then
         Room := False;
         R.Ok := False;
         return;
      end if;
      R.At_Pos := Data_End;
   end Layer;

   procedure Version_End (Data : Byte_Array; From : Big; To : Big; Line_End : out Big) with
     Pre  => Data'First = 0 and then From in 0 .. To and then To <= Data'Length,
     Post => Line_End in From .. To
   is
   begin
      for K in From .. To - 1 loop
         if Data (K) = Carriage_Return then
            Line_End := K;
            return;
         end if;
         if Data (K) < First_Printable or else Data (K) > Last_Printable then
            exit;
         end if;
      end loop;
      Line_End := To;
   end Version_End;

   procedure Frame_Rows
     (Data       : Byte_Array;
      Base       : Length;
      From       : Big;
      To         : Big;
      Words      : in out Word_Array;
      Word_Count : in out Length;
      Texts      : in out Text_Array;
      Text_Count : in out Length;
      Store      : in out Byte_Array;
      Where      : in out Region_Map;
      Image      : out Row_Image;
      Framed     : out Boolean;
      Room       : out Boolean)
   with
     Pre  => Data'First = 0 and then Words'First = 0 and then Texts'First = 0 and then From in 0 .. To
       and then To <= Data'Length and then Data'Length <= U32_Last - Base and then Word_Count <= Words'Length
       and then Text_Count <= Texts'Length,
     Post => Word_Count <= Words'Length and then Text_Count <= Texts'Length
       and then (for all U in Stored => (if U /= T_Icon_Layer then Where (U) = Where'Old (U)))
   is
      Line_End : Big;
      R        : Cursor;
      Data_End : Big;
      Value    : U32;
      Count    : U32;
      Path_End : Big;
      Part     : Span;
      First    : Length;
      Layers   : Length;
   begin
      Image := Blank;
      Framed := False;
      Room := True;
      Version_End (Data, From, To, Line_End);
      if Line_End = From or else Line_End > To - 2 or else Data (Line_End + 1) /= 0 then
         return;
      end if;
      Set_Span_Field (Image, T_Icon_Edit, Edit_Version_Slot, (First => U32 (Base + From), Len => U32 (Line_End - From)));
      R := (At_Pos => Line_End + 2, Stop => To, Ok => True);
      Class (Data, Base, R, Texts, Text_Count, Image, T_Icon_Edit, Edit_Class_Slot, Data_End);
      if not R.Ok or else Data_End /= To then
         return;
      end if;
      Get_Half (Data, R, Value);
      Set_Field (Image, T_Icon_Edit, Edit_Unknown0_Slot, Value);
      Get_Half (Data, R, Value);
      Set_Field (Image, T_Icon_Edit, Edit_Unknown2_Slot, Value);
      Get_Word (Data, R, Value);
      R.Ok := R.Ok and then Value = Path_Magic;
      Get_Word (Data, R, Value);
      if not R.Ok or else Big (Value) > R.Stop - R.At_Pos then
         return;
      end if;
      Path_End := R.At_Pos + Big (Value);
      Get_Half (Data, R, Value);
      Set_Field (Image, T_Icon_Edit, Edit_Path_Type_Slot, Value);
      Get_Half (Data, R, Count);
      First := Text_Count;
      for K in 1 .. Big (Count) loop
         pragma Loop_Invariant (Valid (Data, R) and then R.Stop = To and then Text_Count <= Texts'Length
                                and then First <= Text_Count);
         Get_Byte (Data, R, Value);
         Get_Span (Data, Base, R, Big (Value), Part);
         Add_Text (Texts, Text_Count, Part, R.Ok);
         exit when not R.Ok;
      end loop;
      if not R.Ok or else R.At_Pos /= Path_End then
         return;
      end if;
      Set_Span_Field (Image, T_Icon_Edit, Edit_Path_Slot, (First => U32 (First), Len => U32 (Text_Count - First)));
      Get_Counted (Data, Base, R, Part);
      Set_Span_Field (Image, T_Icon_Edit, Edit_Composite_Slot, Part);
      Get_Word (Data, R, Count);
      if not R.Ok or else Big (Count) > To - From then
         return;
      end if;
      Layers := Lw.Store.Count (Where, T_Icon_Layer);
      for K in 1 .. Big (Count) loop
         pragma Loop_Invariant (Valid (Data, R) and then R.Stop = To and then Text_Count <= Texts'Length
                                and then (for all U in Stored => (if U /= T_Icon_Layer then Where (U) = Where'Loop_Entry (U)))
                                and then Layers <= Lw.Store.Count (Where, T_Icon_Layer));
         Layer (Data, Base, R, Texts, Text_Count, Store, Where, Room);
         exit when not R.Ok;
      end loop;
      if not R.Ok then
         return;
      end if;
      Set_Span_Field
        (Image, T_Icon_Edit, Edit_Layers_Slot, (First => U32 (Layers), Len => U32 (Lw.Store.Count (Where, T_Icon_Layer) - Layers)));
      First := Text_Count;
      for K in 1 .. Trailer_Texts loop
         pragma Loop_Invariant (Valid (Data, R) and then R.Stop = To and then Text_Count <= Texts'Length
                                and then First <= Text_Count);
         Get_Counted (Data, Base, R, Part);
         Add_Text (Texts, Text_Count, Part, R.Ok);
      end loop;
      Set_Span_Field (Image, T_Icon_Edit, Edit_Texts_Slot, (First => U32 (First), Len => U32 (Text_Count - First)));
      First := Word_Count;
      for K in 1 .. Trailer_Words loop
         pragma Loop_Invariant (Valid (Data, R) and then R.Stop = To and then Word_Count <= Words'Length
                                and then First <= Word_Count);
         Get_Word (Data, R, Value);
         Add_Word (Words, Word_Count, Value, R.Ok);
      end loop;
      Set_Span_Field (Image, T_Icon_Edit, Edit_Words_Slot, (First => U32 (First), Len => U32 (Word_Count - First)));
      Get_Counted (Data, Base, R, Part);
      Set_Span_Field (Image, T_Icon_Edit, Edit_Font_Slot, Part);
      First := Word_Count;
      for K in 1 .. Trailer_Bytes loop
         pragma Loop_Invariant (Valid (Data, R) and then R.Stop = To and then Word_Count <= Words'Length
                                and then First <= Word_Count);
         Get_Byte (Data, R, Value);
         Add_Word (Words, Word_Count, Value, R.Ok);
      end loop;
      Set_Span_Field (Image, T_Icon_Edit, Edit_Bytes_Slot, (First => U32 (First), Len => U32 (Word_Count - First)));
      Framed := R.Ok and then R.At_Pos = To;
   end Frame_Rows;

   procedure Frame
     (Data       : Byte_Array;
      Base       : Length;
      From       : Big;
      To         : Big;
      Words      : in out Word_Array;
      Word_Count : in out Length;
      Texts      : in out Text_Array;
      Text_Count : in out Length;
      Store      : in out Byte_Array;
      Where      : in out Region_Map;
      Row        : out Big;
      Framed     : out Boolean;
      Room       : out Boolean)
   is
      Words_0  : constant Length := Word_Count;
      Texts_0  : constant Length := Text_Count;
      Layers_0 : constant Length := Lw.Store.Count (Where, T_Icon_Layer);
      Image    : Row_Image;
      Added    : Boolean := False;
   begin
      Row := Lw.Store.Count (Where, T_Icon_Edit);
      Frame_Rows
        (Data, Base, From, To, Words, Word_Count, Texts, Text_Count, Store, Where, Image, Framed, Room);
      if Framed then
         Append (Store, Where, T_Icon_Edit, Image, Added);
         Room := Room and then Added;
      end if;
      Framed := Framed and then Added;
      if not Framed then
         Word_Count := Words_0;
         Text_Count := Texts_0;
         if Layers_0 <= Lw.Store.Count (Where, T_Icon_Layer) then
            Truncate (Where, T_Icon_Layer, Layers_0);
         end if;
      end if;
   end Frame;

   function In_Range (First : Big; N : Big; Len : Big) return Boolean is
     (First >= 0 and then N >= 0 and then First <= Len and then N <= Len - First);

   procedure Patch_Length (Target : in out Byte_Array; S : Sink; Length_At : Big) with
     Pre => S.Pos in 0 .. Pos_Cap
   is
      Value : U32;
   begin
      if Length_At < 0 or else not S.Writing or else S.Pos > Target'Length or else Length_At + Word_Len > S.Pos then
         return;
      end if;
      Value := U32 ((S.Pos - Length_At - Word_Len) mod (U32_Last + 1));
      for K in 0 .. Word_Len - 1 loop
         Target (Target'First + Length_At + Big (K)) := Byte_Of (Value, Byte_Bits * (Word_Len - 1 - K));
      end loop;
   end Patch_Length;

   procedure Put_Texts
     (Target : in out Byte_Array; S : in out Sink; Pool : Byte_Array; Texts : Text_Array; First : Big; N : Big;
      Counted : Boolean)
   with
     Pre  => Pool'First = 0 and then Texts'First = 0 and then S.Pos in 0 .. Pos_Cap,
     Post => S.Pos in 0 .. Pos_Cap and then S.Mark_Count = S'Old.Mark_Count and then S.Recording = S'Old.Recording
       and then S.Writing = S'Old.Writing
   is
   begin
      if not In_Range (First, N, Texts'Length) then
         S.Ok := False;
         return;
      end if;
      for K in First .. First + N - 1 loop
         pragma Loop_Invariant (S.Pos in 0 .. Pos_Cap and then S.Mark_Count = S'Loop_Entry.Mark_Count
                                and then S.Recording = S'Loop_Entry.Recording and then S.Writing = S'Loop_Entry.Writing);
         if Counted then
            Put32 (Target, S, Texts (K).Content.Len);
         elsif Texts (K).Content.Len > Byte_Limit then
            S.Ok := False;
         else
            Put (Target, S, U8 (Texts (K).Content.Len));
         end if;
         Put_Span (Target, S, Pool, Texts (K).Content);
      end loop;
   end Put_Texts;

   procedure Put_Class
     (Target    : in out Byte_Array;
      S         : in out Sink;
      Pool      : Byte_Array;
      Texts     : Text_Array;
      Image     : Row_Image;
      T         : Table_Id;
      Slot      : Natural;
      Length_At : out Big)
   with
     Pre  => Pool'First = 0 and then Texts'First = 0 and then S.Pos in 0 .. Pos_Cap
       and then Slot <= Natural'Last - Version_Halves,
     Post => S.Pos in 0 .. Pos_Cap and then S.Mark_Count = S'Old.Mark_Count and then S.Recording = S'Old.Recording
       and then S.Writing = S'Old.Writing
   is
      Start : constant Big := S.Pos;
      Names : constant Span := Span_Of (Image, T, Slot);
      Total : Big := 1;
   begin
      Length_At := -1;
      if Names.Len = 0 or else not In_Range (Big (Names.First), Big (Names.Len), Texts'Length) then
         S.Ok := False;
         return;
      end if;
      for K in Big (Names.First) .. Big (Names.First) + Big (Names.Len) - 1 loop
         pragma Loop_Invariant (Total in 1 .. Byte_Limit);
         if Texts (K).Content.Len = 0 or else Big (Texts (K).Content.Len) >= Byte_Limit - Total then
            S.Ok := False;
            return;
         end if;
         Total := Total + 1 + Big (Texts (K).Content.Len);
      end loop;
      Put32 (Target, S, Class_Levels);
      Put (Target, S, U8 (Total));
      Put_Texts (Target, S, Pool, Texts, Big (Names.First), Big (Names.Len), False);
      Put (Target, S, 0);
      for K in 1 .. Name_Align - 1 loop
         pragma Loop_Invariant (S.Pos in 0 .. Pos_Cap and then S.Mark_Count = S'Loop_Entry.Mark_Count
                                and then S.Recording = S'Loop_Entry.Recording and then S.Writing = S'Loop_Entry.Writing);
         exit when (S.Pos - Start) mod Name_Align = 0;
         Put (Target, S, 0);
      end loop;
      for K in 1 .. Version_Halves loop
         pragma Loop_Invariant (S.Pos in 0 .. Pos_Cap and then S.Mark_Count = S'Loop_Entry.Mark_Count
                                and then S.Recording = S'Loop_Entry.Recording and then S.Writing = S'Loop_Entry.Writing);
         Put16 (Target, S, Field_Of (Image, T, Slot + K));
      end loop;
      Length_At := S.Pos;
      Put32 (Target, S, 0);
   end Put_Class;

   procedure Put_Layer
     (Row    : Big;
      Pool   : Byte_Array;
      Texts  : Text_Array;
      Store  : Byte_Array;
      Where  : Region_Map;
      Base   : Big;
      Target : in out Byte_Array;
      Marks  : in out Extent_Array;
      S      : in out Sink)
   with
     Pre  => Pool'First = 0 and then Texts'First = 0 and then Sound (S, Marks),
     Post => Sound (S, Marks) and then S.Writing = S'Old.Writing and then S.Recording = S'Old.Recording
   is
      Start     : constant Big := S.Pos;
      Image     : Row_Image;
      Length_At : Big;
      Form      : U32;
      Pixels    : Span;
      Mask      : Span;
      Whole     : Span;
      Body_Len  : Big;
      Name      : Span;
   begin
      if Row not in 0 .. Lw.Store.Count (Where, T_Icon_Layer) - 1 then
         S.Ok := False;
         return;
      end if;
      Image := Load (Store, Where, T_Icon_Layer, Row);
      Put_Class (Target, S, Pool, Texts, Image, T_Icon_Layer, Layer_Class_Slot, Length_At);
      Put32 (Target, S, Field_Of (Image, T_Icon_Layer, Layer_Unknown0_Slot));
      Put32 (Target, S, Field_Of (Image, T_Icon_Layer, Layer_Unknown4_Slot));
      Form := Field_Of (Image, T_Icon_Layer, Layer_Form_Slot);
      Pixels := Span_Of (Image, T_Icon_Layer, Layer_Pixels_Slot);
      Mask := Span_Of (Image, T_Icon_Layer, Layer_Mask_Slot);
      Whole := Span_Of (Image, T_Icon_Layer, Layer_Picture_Slot);
      if Form = U32 (Picture_Form'Pos (Other_Picture)) then
         Put32 (Target, S, Whole.Len);
         Put_Span (Target, S, Pool, Whole);
      elsif Form <= U32 (Picture_Form'Pos (Picture_Form'Last)) then
         Body_Len := Pixmap_Head + Big (Pixels.Len) + Big (Mask.Len);
         if Body_Len > U32_Last - Instruction_Head then
            S.Ok := False;
            return;
         end if;
         Put32 (Target, S, U32 (Body_Len + Instruction_Head));
         Put16 (Target, S, (if Form = U32 (Picture_Form'Pos (Pixmap_Picture)) then Pixmap_Opcode else Masked_Opcode));
         Put32 (Target, S, U32 (Body_Len));
         Put32 (Target, S, Pixels.Len);
         for K in 0 .. Rect_Halves - 1 loop
            pragma Loop_Invariant (Sound (S, Marks) and then S.Mark_Count = S'Loop_Entry.Mark_Count
                                   and then S.Recording = S'Loop_Entry.Recording and then S.Writing = S'Loop_Entry.Writing);
            Put16 (Target, S, Field_Of (Image, T_Icon_Layer, Layer_Top_Slot + K));
         end loop;
         Put16 (Target, S, Field_Of (Image, T_Icon_Layer, Layer_Depth_Slot));
         Put32 (Target, S, Field_Of (Image, T_Icon_Layer, Layer_Unknown20_Slot));
         Put32 (Target, S, Field_Of (Image, T_Icon_Layer, Layer_Unknown24_Slot));
         Put16 (Target, S, Field_Of (Image, T_Icon_Layer, Layer_Unknown28_Slot));
         Put_Span (Target, S, Pool, Pixels);
         Put_Span (Target, S, Pool, Mask);
      else
         S.Ok := False;
         return;
      end if;
      Name := Span_Of (Image, T_Icon_Layer, Layer_Name_Slot);
      Put32 (Target, S, Name.Len);
      Put_Span (Target, S, Pool, Name);
      Put (Target, S, U8 (Field_Of (Image, T_Icon_Layer, Layer_End0_Slot) mod U8_Modulus));
      Put (Target, S, U8 (Field_Of (Image, T_Icon_Layer, Layer_End1_Slot) mod U8_Modulus));
      Put16 (Target, S, Field_Of (Image, T_Icon_Layer, Layer_End2_Slot));
      Patch_Length (Target, S, Length_At);
      Mark (Marks, S, Base, T_Icon_Layer, Row, Start, S.Pos - Start);
   end Put_Layer;

   procedure Encode
     (Row    : Big;
      Pool   : Byte_Array;
      Words  : Word_Array;
      Texts  : Text_Array;
      Store  : Byte_Array;
      Where  : Region_Map;
      Base   : Big;
      Target : in out Byte_Array;
      Marks  : in out Extent_Array;
      S      : in out Sink)
   is
      Start     : constant Big := S.Pos;
      Image     : Row_Image;
      Length_At : Big;
      Path      : Span;
      Path_Len  : Big := Half_Len + Half_Len;
      Run       : Span;
      Part      : Span;
   begin
      if Row not in 0 .. Lw.Store.Count (Where, T_Icon_Edit) - 1 then
         S.Ok := False;
         return;
      end if;
      Image := Load (Store, Where, T_Icon_Edit, Row);
      Put_Span (Target, S, Pool, Span_Of (Image, T_Icon_Edit, Edit_Version_Slot));
      Put (Target, S, Carriage_Return);
      Put (Target, S, 0);
      Put_Class (Target, S, Pool, Texts, Image, T_Icon_Edit, Edit_Class_Slot, Length_At);
      Put16 (Target, S, Field_Of (Image, T_Icon_Edit, Edit_Unknown0_Slot));
      Put16 (Target, S, Field_Of (Image, T_Icon_Edit, Edit_Unknown2_Slot));
      Put32 (Target, S, Path_Magic);
      Path := Span_Of (Image, T_Icon_Edit, Edit_Path_Slot);
      if not In_Range (Big (Path.First), Big (Path.Len), Texts'Length) then
         S.Ok := False;
         return;
      end if;
      for K in Big (Path.First) .. Big (Path.First) + Big (Path.Len) - 1 loop
         pragma Loop_Invariant (Path_Len in 0 .. U32_Last);
         if Big (Texts (K).Content.Len) >= U32_Last - Path_Len then
            S.Ok := False;
            return;
         end if;
         Path_Len := Path_Len + 1 + Big (Texts (K).Content.Len);
      end loop;
      Put32 (Target, S, U32 (Path_Len));
      Put16 (Target, S, Field_Of (Image, T_Icon_Edit, Edit_Path_Type_Slot));
      Put16 (Target, S, Path.Len);
      Put_Texts (Target, S, Pool, Texts, Big (Path.First), Big (Path.Len), False);
      Part := Span_Of (Image, T_Icon_Edit, Edit_Composite_Slot);
      Put32 (Target, S, Part.Len);
      Put_Span (Target, S, Pool, Part);
      Run := Span_Of (Image, T_Icon_Edit, Edit_Layers_Slot);
      Put32 (Target, S, Run.Len);
      for K in Big (Run.First) .. Big (Run.First) + Big (Run.Len) - 1 loop
         pragma Loop_Invariant (Sound (S, Marks) and then S.Recording = S'Loop_Entry.Recording
                                and then S.Writing = S'Loop_Entry.Writing);
         Put_Layer (K, Pool, Texts, Store, Where, Base, Target, Marks, S);
      end loop;
      Run := Span_Of (Image, T_Icon_Edit, Edit_Texts_Slot);
      if Run.Len /= Trailer_Texts then
         S.Ok := False;
         return;
      end if;
      Put_Texts (Target, S, Pool, Texts, Big (Run.First), Big (Run.Len), True);
      Run := Span_Of (Image, T_Icon_Edit, Edit_Words_Slot);
      if Run.Len /= Trailer_Words or else not In_Range (Big (Run.First), Big (Run.Len), Words'Length) then
         S.Ok := False;
         return;
      end if;
      for K in Big (Run.First) .. Big (Run.First) + Big (Run.Len) - 1 loop
         pragma Loop_Invariant (Sound (S, Marks) and then S.Mark_Count = S'Loop_Entry.Mark_Count
                                and then S.Recording = S'Loop_Entry.Recording and then S.Writing = S'Loop_Entry.Writing);
         Put32 (Target, S, Words (K).Value);
      end loop;
      Part := Span_Of (Image, T_Icon_Edit, Edit_Font_Slot);
      Put32 (Target, S, Part.Len);
      Put_Span (Target, S, Pool, Part);
      Run := Span_Of (Image, T_Icon_Edit, Edit_Bytes_Slot);
      if Run.Len /= Trailer_Bytes or else not In_Range (Big (Run.First), Big (Run.Len), Words'Length) then
         S.Ok := False;
         return;
      end if;
      for K in Big (Run.First) .. Big (Run.First) + Big (Run.Len) - 1 loop
         pragma Loop_Invariant (Sound (S, Marks) and then S.Mark_Count = S'Loop_Entry.Mark_Count
                                and then S.Recording = S'Loop_Entry.Recording and then S.Writing = S'Loop_Entry.Writing);
         Put (Target, S, U8 (Words (K).Value mod U8_Modulus));
      end loop;
      Patch_Length (Target, S, Length_At);
      Mark (Marks, S, Base, T_Icon_Edit, Row, Start, S.Pos - Start);
   end Encode;

end Lw.Icon_Edits;
