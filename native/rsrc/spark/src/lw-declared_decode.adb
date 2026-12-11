with Lw.Row_Places; use Lw.Row_Places;
with Lw.Imports;
with Lw.Declared_Tags;    use Lw.Declared_Tags;

package body Lw.Declared_Decode is

   Picture_Png_Head : constant := 13;
   Picture_Mng_Head : constant := 28;
   Image_Header_Len : constant := 16;
   Image_Png_At     : constant := 46;
   Image_Padded_At  : constant := 48;
   Byte_Bits        : constant := 8;
   Icon_Pixels      : constant := 32 * 32;
   Half             : constant := 2;
   Word             : constant := 4;
   Emf_Header_Type  : constant := 1;
   Emf_End_Type     : constant := 14;
   Emf_Fixed_Head   : constant := 88;
   Emf_Record_Head  : constant := 8;
   Emf_Alignment    : constant := 4;

   procedure Set_Field (Image : in out Row_Image; T : Table_Id; Slot : Natural; Value : U32) is
      Ps : constant Place_Desc := Places (T);
   begin
      if Slot < Ps.Count and then Readable (Ps.Items (Slot)) then
         Set (Image, Ps.Items (Slot), Value);
      end if;
   end Set_Field;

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

   procedure Set_Span_Field (Image : in out Row_Image; T : Table_Id; Slot : Natural; Value : Span) is
      Ps : constant Place_Desc := Places (T);
   begin
      if Slot < Ps.Count and then Fits (Max_Row, Ps.Items (Slot).Offset, Span_Size) then
         Set_Span (Image, Ps.Items (Slot).Offset, Value);
      end if;
   end Set_Span_Field;

   procedure Set_Rows (Image : in out Row_Image; T : Table_Id; Slot : Natural; First : Big; Count : Big) is
      Ps : constant Place_Desc := Places (T);
   begin
      if Slot < Ps.Count and then Fits (Max_Row, Ps.Items (Slot).Offset, Span_Size) and then First in 0 .. U32_Last
        and then Count in 0 .. U32_Last
      then
         Set (Image, Word_At (Ps.Items (Slot).Offset), U32 (First));
         Set (Image, Word_At (Ps.Items (Slot).Offset + Word_Size), U32 (Count));
      end if;
   end Set_Rows;

   function Tag_Framing (Version : U32) return Framing is
     (if (Version and Version_Mask) >= Version_15_0 then Length_Framed
      elsif (Version and Version_Mask) >= Version_8_0 then Bare else Self_Length);

   function Blank_Of (T : Table_Id; Section : U32; Form : U32) return Row_Image is
      Image : Row_Image := Blank;
   begin
      Set_Field (Image, T, Section_Slot, Section);
      if T not in T_Icon | T_Picture_Chunk | T_Tag_Entry | T_Font | T_Metafile_Record
        and then Places (T).Count > Form_Slot
      then
         Set_Field (Image, T, Form_Slot, Form);
      end if;
      return Image;
   end Blank_Of;

   procedure Push
     (Store : in out Byte_Array; Where : in out Region_Map; T : Stored; Image : Row_Image; Row : out Big;
      Result : out Outcome)
   is
      Ok : Boolean;
   begin
      Row := Count (Where, T);
      Append (Store, Where, T, Image, Ok);
      Result := (if Ok then Decoded else No_Room);
   end Push;

   function Settle (R : Reader) return Outcome is
     (if not R.Room then No_Room elsif not R.Ok then Faulted else Decoded);

   procedure Head_Of
     (L : Layout; T : Stored; Pool : Byte_Array; Lo, Len : Big; First : Row_Image; Words : in out Word_Array;
      Texts : in out Text_Array; Store : in out Byte_Array; Where : in out Region_Map; F : in out Fill; Row : out Big;
      Result : out Outcome)
   with
     Pre  => Pool'First = 0 and then Pool'Length <= U32_Last and then Fits (Pool'Length, Lo, Len)
       and then Fits_Out (Words, Texts, F),
     Post => Fits_Out (Words, Texts, F)
   is
      R     : Reader := (Lo => Lo, Len => Len, At_Pos => 0, Ok => True, Room => True);
      Image : Row_Image := First;
   begin
      Row := 0;
      Read (L, T, Pool, R, Image, Words, Texts, Store, Where, F);
      Result := Settle (R);
      if Result = Decoded and then R.At_Pos /= Len then
         Result := Faulted;
      end if;
      if Result = Decoded then
         Push (Store, Where, T, Image, Row, Result);
      end if;
   end Head_Of;

   procedure Bookmark_Entries
     (Pool : Byte_Array; R : in out Reader; N : U32; Leading : Positive; Words : in out Word_Array;
      Texts : in out Text_Array; Store : in out Byte_Array; Where : in out Region_Map; F : in out Fill)
   with
     Pre  => Valid (Pool, R) and then Fits_Out (Words, Texts, F) and then Leading <= 2,
     Post => Valid (Pool, R) and then R.Lo = R'Old.Lo and then R.Len = R'Old.Len
       and then Fits_Out (Words, Texts, F) and then F.Texts >= F'Old.Texts
       and then F.Words >= F'Old.Words
   is
      Elem  : Row_Image;
      Value : U32;
      Text  : Span;
   begin
      for K in 1 .. Big (N) loop
         pragma Loop_Invariant (Valid (Pool, R) and then R.Lo = R'Loop_Entry.Lo and then R.Len = R'Loop_Entry.Len
                                and then Fits_Out (Words, Texts, F)
                                and then F.Texts >= F'Loop_Entry.Texts and then F.Words >= F'Loop_Entry.Words);
         exit when not R.Ok;
         for W in 1 .. Leading loop
            pragma Loop_Invariant (Valid (Pool, R) and then R.Lo = R'Loop_Entry.Lo and then R.Len = R'Loop_Entry.Len
                                   and then Fits_Out (Words, Texts, F)
                                   and then F.Texts >= F'Loop_Entry.Texts and then F.Words >= F'Loop_Entry.Words);
            Elem := Blank;
            Get_Int (Pool, R, Be32, Value);
            Set (Elem, Word_At (0), Value);
            if R.Ok then
               Add (T_Word, Elem, Words, Texts, Store, Where, F, R);
            end if;
         end loop;
         Elem := Blank;
         Get_Int (Pool, R, Be32, Value);
         Take (R, Big (Value), Text);
         Set_Span (Elem, 0, Text);
         if R.Ok then
            Add (T_Text, Elem, Words, Texts, Store, Where, F, R);
         end if;
      end loop;
   end Bookmark_Entries;

   procedure Bookmarks
     (Pool : Byte_Array; Lo, Len : Big; Section : U32; Words : in out Word_Array; Texts : in out Text_Array;
      Store : in out Byte_Array; Where : in out Region_Map; F : in out Fill; Row : out Big; Result : out Outcome)
   with
     Pre  => Pool'First = 0 and then Pool'Length <= U32_Last and then Fits (Pool'Length, Lo, Len)
       and then Fits_Out (Words, Texts, F),
     Post => Fits_Out (Words, Texts, F)
   is
      R       : Reader := (Lo => Lo, Len => Len, At_Pos => 0, Ok => True, Room => True);
      Image   : Row_Image := Blank_Of (T_Text_Block, Section, Form_Code (Text_Form'Pos (Text_Bookmarks)));
      Texts_0 : constant Big := F.Texts;
      Words_0 : constant Big := F.Words;
      First   : U32;
      Second  : U32;
      Text    : Span;
   begin
      Row := 0;
      Get_Int (Pool, R, Be32, First);
      if R.Ok and then Big (First) > Len then
         R.Ok := False;
      end if;
      if R.Ok then
         Bookmark_Entries (Pool, R, First, 2, Words, Texts, Store, Where, F);
      end if;
      Get_Int (Pool, R, Be32, Second);
      if R.Ok and then Big (Second) > Len then
         R.Ok := False;
      end if;
      if R.Ok then
         Bookmark_Entries (Pool, R, Second, 1, Words, Texts, Store, Where, F);
      end if;
      Result := Settle (R);
      if Result /= Decoded then
         return;
      end if;
      Set_Field (Image, T_Text_Block, Text_Block_Slot (F_Value), First);
      Set_Rows (Image, T_Text_Block, Text_Block_Slot (F_Texts), Texts_0, F.Texts - Texts_0);
      Set_Rows (Image, T_Text_Block, Text_Block_Slot (F_Words), Words_0, F.Words - Words_0);
      Text := (First => U32 (R.Lo + R.At_Pos), Len => U32 (Left (R)));
      Set_Span_Field (Image, T_Text_Block, Text_Block_Slot (F_Rest), Text);
      Push (Store, Where, T_Text_Block, Image, Row, Result);
   end Bookmarks;

   procedure C_Heap
     (Pool : Byte_Array; Lo, Len : Big; Section : U32; Words : in out Word_Array; Texts : in out Text_Array;
      Store : in out Byte_Array; Where : in out Region_Map; F : in out Fill; Row : out Big; Result : out Outcome)
   with
     Pre  => Pool'First = 0 and then Pool'Length <= U32_Last and then Fits (Pool'Length, Lo, Len)
       and then Fits_Out (Words, Texts, F),
     Post => Fits_Out (Words, Texts, F)
   is
      R          : Reader := (Lo => Lo, Len => Len, At_Pos => 0, Ok => True, Room => True);
      Image      : Row_Image := Blank_Of (T_C_Heap, Section, 0);
      Words_0    : constant Big := F.Words;
      Stated     : U32;
      Table_Len  : U32;
      Stream_Len : Big;
      Value      : U32;
      Elem       : Row_Image;
   begin
      Row := 0;
      Result := Faulted;
      if Len < 2 * Word then
         return;
      end if;
      R.At_Pos := Len - Word;
      Get_Int (Pool, R, Be32, Table_Len);
      if not R.Ok or else Table_Len mod Half /= 0 or else Big (Table_Len) > Len - 2 * Word then
         return;
      end if;
      R.At_Pos := 0;
      Get_Int (Pool, R, Be32, Stated);
      if not R.Ok or else Big (Stated) /= Len - Word then
         return;
      end if;
      Stream_Len := Len - 2 * Word - Big (Table_Len);
      R := (Lo => Lo, Len => Len - Word, At_Pos => Word + Stream_Len, Ok => True, Room => True);
      for K in 1 .. Big (Table_Len) / Half loop
         pragma Loop_Invariant (Valid (Pool, R) and then R.Lo = Lo and then R.Len = Len - Word
                                and then Fits_Out (Words, Texts, F) and then F.Words >= Words_0);
         exit when not R.Ok;
         Get_Int (Pool, R, Be16, Value);
         if R.Ok then
            Elem := Blank;
            Set (Elem, Word_At (0), Value);
            Add (T_Word, Elem, Words, Texts, Store, Where, F, R);
         end if;
      end loop;
      if R.Ok and then Left (R) /= 0 then
         R.Ok := False;
      end if;
      Result := Settle (R);
      if Result /= Decoded then
         return;
      end if;
      Set_Span_Field (Image, T_C_Heap, C_Heap_Slot (F_Tail), (First => U32 (Lo + Word), Len => U32 (Stream_Len)));
      Set_Rows (Image, T_C_Heap, C_Heap_Slot (F_Records), 0, 0);
      Set_Rows (Image, T_C_Heap, C_Heap_Slot (F_Values), Words_0, F.Words - Words_0);
      Push (Store, Where, T_C_Heap, Image, Row, Result);
   end C_Heap;

   procedure Directory
     (Pool : Byte_Array; Lo, Len : Big; Section : U32; Words : in out Word_Array; Texts : in out Text_Array;
      Store : in out Byte_Array; Where : in out Region_Map; F : in out Fill; Row : out Big; Result : out Outcome)
   with
     Pre  => Pool'First = 0 and then Pool'Length <= U32_Last and then Fits (Pool'Length, Lo, Len)
       and then Fits_Out (Words, Texts, F),
     Post => Fits_Out (Words, Texts, F)
   is
      R     : Reader := (Lo => Lo, Len => Len, At_Pos => 0, Ok => True, Room => True);
      Image : Row_Image := Blank_Of (T_Directory, Section, 0);
      First : constant Big := Count (Where, T_Directory_Entry);
      N     : U32;
      Elem  : Row_Image;
   begin
      Row := 0;
      Read (Directory_Head, T_Directory, Pool, R, Image, Words, Texts, Store, Where, F);
      Get_Int (Pool, R, Be32, N);
      if R.Ok and then Big (N) > Len then
         R.Ok := False;
      end if;
      for K in 1 .. Big (N) loop
         pragma Loop_Invariant (Valid (Pool, R) and then R.Lo = Lo and then R.Len = Len
                                and then Fits_Out (Words, Texts, F));
         exit when not R.Ok;
         Elem := Blank;
         Read (Element_Directory_Entry, T_Directory_Entry, Pool, R, Elem, Words, Texts, Store, Where, F);
         if R.Ok then
            Skip_Zeros (Pool, R, (Word - R.At_Pos mod Word) mod Word);
         end if;
         if R.Ok then
            Add (T_Directory_Entry, Elem, Words, Texts, Store, Where, F, R);
         end if;
      end loop;
      Result := Settle (R);
      if Result = Decoded and then R.At_Pos /= Len then
         Result := Faulted;
      end if;
      if Result = Decoded then
         Set_Rows (Image, T_Directory, Directory_Slot (F_Entries), First, Big (N));
         Push (Store, Where, T_Directory, Image, Row, Result);
      end if;
   end Directory;

   procedure Scopes
     (Pool : Byte_Array; Lo, Len : Big; Section : U32; Words : in out Word_Array; Texts : in out Text_Array;
      Store : in out Byte_Array; Where : in out Region_Map; F : in out Fill; Row : out Big; Result : out Outcome)
   with
     Pre  => Pool'First = 0 and then Pool'Length <= U32_Last and then Fits (Pool'Length, Lo, Len)
       and then Fits_Out (Words, Texts, F),
     Post => Fits_Out (Words, Texts, F)
   is
      R     : Reader := (Lo => Lo, Len => Len, At_Pos => 0, Ok => True, Room => True);
      Image : Row_Image := Blank_Of (T_Number_Block, Section, Form_Code (Number_Form'Pos (Scopes_Form)));
      First : constant Big := Count (Where, T_Number_Record);
      N     : U32;
      Lead  : U32;
      Value : U32;
      Elem  : Row_Image;
      Rest  : Span;
   begin
      Row := 0;
      Get_Int (Pool, R, Be32, N);
      if R.Ok and then Big (N) > Len then
         R.Ok := False;
      end if;
      for K in 1 .. Big (N) loop
         pragma Loop_Invariant (Valid (Pool, R) and then R.Lo = Lo and then R.Len = Len
                                and then Fits_Out (Words, Texts, F));
         exit when not R.Ok;
         Get_Int (Pool, R, Byte, Lead);
         Value := 0;
         if Lead = Scope_Lead'Pos (Item_Lead) or else Lead = Scope_Lead'Pos (Open_Lead) then
            Get_Int (Pool, R, Be32, Value);
         elsif Lead /= Scope_Lead'Pos (Close_Lead) then
            R.Ok := False;
         end if;
         if R.Ok then
            Elem := Blank;
            Set_Field (Elem, T_Number_Record, Number_Record_Slot (F_Word), Value);
            Set_Field (Elem, T_Number_Record, Number_Record_Slot (F_Byte), Lead);
            Add (T_Number_Record, Elem, Words, Texts, Store, Where, F, R);
         end if;
      end loop;
      Result := Settle (R);
      if Result /= Decoded then
         return;
      end if;
      Set_Rows (Image, T_Number_Block, Number_Block_Slot (F_Words), F.Words, 0);
      Set_Rows (Image, T_Number_Block, Number_Block_Slot (F_Records), First, Count (Where, T_Number_Record) - First);
      Rest := (First => U32 (R.Lo + R.At_Pos), Len => U32 (Left (R)));
      Set_Span_Field (Image, T_Number_Block, Number_Block_Slot (F_Rest), Rest);
      Push (Store, Where, T_Number_Block, Image, Row, Result);
   end Scopes;

   procedure Paths
     (Pool : Byte_Array; Lo, Len : Big; Section : U32; Words : in out Word_Array; Texts : in out Text_Array;
      Store : in out Byte_Array; Where : in out Region_Map; F : in out Fill; Row : out Big; Result : out Outcome)
   with
     Pre  => Pool'First = 0 and then Pool'Length <= U32_Last and then Fits (Pool'Length, Lo, Len)
       and then Fits_Out (Words, Texts, F),
     Post => Fits_Out (Words, Texts, F)
   is
      R       : Reader := (Lo => Lo, Len => Len, At_Pos => 0, Ok => True, Room => True);
      Image   : Row_Image := Blank_Of (T_Text_Block, Section, Form_Code (Text_Form'Pos (Text_Paths)));
      Texts_0 : constant Big := F.Texts;
      Words_0 : constant Big := F.Words;
      N       : U32;
      Stated  : U32;
      Kind    : U32;
      Count   : U32;
      Size    : U32;
      Start   : Big;
      Elem    : Row_Image;
      Text    : Span;
   begin
      Row := 0;
      Get_Int (Pool, R, Be32, N);
      if R.Ok and then Big (N) > Len then
         R.Ok := False;
      end if;
      for K in 1 .. Big (N) loop
         pragma Loop_Invariant (Valid (Pool, R) and then R.Lo = Lo and then R.Len = Len
                                and then Fits_Out (Words, Texts, F) and then F.Texts >= Texts_0
                                and then F.Words >= Words_0);
         exit when not R.Ok;
         Expect (Pool, R, Path_Magic, Be32);
         Get_Int (Pool, R, Be32, Stated);
         Start := R.At_Pos;
         Get_Int (Pool, R, Be16, Kind);
         Get_Int (Pool, R, Be16, Count);
         if R.Ok then
            Elem := Blank;
            Set (Elem, Word_At (0), Kind);
            Add (T_Word, Elem, Words, Texts, Store, Where, F, R);
         end if;
         if R.Ok then
            Elem := Blank;
            Set (Elem, Word_At (0), Count);
            Add (T_Word, Elem, Words, Texts, Store, Where, F, R);
         end if;
         for J in 1 .. Big (Count) loop
            pragma Loop_Invariant (Valid (Pool, R) and then R.Lo = Lo and then R.Len = Len
                                   and then Fits_Out (Words, Texts, F) and then F.Texts >= Texts_0
                                   and then F.Words >= Words_0);
            exit when not R.Ok;
            Get_Int (Pool, R, Byte, Size);
            Take (R, Big (Size), Text);
            if R.Ok then
               Elem := Blank;
               Set_Span (Elem, 0, Text);
               Add (T_Text, Elem, Words, Texts, Store, Where, F, R);
            end if;
         end loop;
         if R.Ok and then R.At_Pos - Start /= Big (Stated) then
            R.Ok := False;
         end if;
      end loop;
      Result := Settle (R);
      if Result /= Decoded then
         return;
      end if;
      Set_Rows (Image, T_Text_Block, Text_Block_Slot (F_Texts), Texts_0, F.Texts - Texts_0);
      Set_Rows (Image, T_Text_Block, Text_Block_Slot (F_Words), Words_0, F.Words - Words_0);
      Text := (First => U32 (R.Lo + R.At_Pos), Len => U32 (Left (R)));
      Set_Span_Field (Image, T_Text_Block, Text_Block_Slot (F_Rest), Text);
      Push (Store, Where, T_Text_Block, Image, Row, Result);
   end Paths;

   procedure Font_Table
     (Pool : Byte_Array; Lo, Len : Big; Section : U32; Words : in out Word_Array; Texts : in out Text_Array;
      Store : in out Byte_Array; Where : in out Region_Map; F : in out Fill; Row : out Big; Result : out Outcome)
   with
     Pre  => Pool'First = 0 and then Pool'Length <= U32_Last and then Fits (Pool'Length, Lo, Len)
       and then Fits_Out (Words, Texts, F),
     Post => Fits_Out (Words, Texts, F)
   is
      R     : Reader := (Lo => Lo, Len => Len, At_Pos => 0, Ok => True, Room => True);
      Image : Row_Image := Blank_Of (T_Font_Table, Section, 0);
      Font  : Row_Image;
      Name  : Span;
      Size  : U32;
      First : constant Big := Count (Where, T_Font);
   begin
      Row := 0;
      Read (Font_Head, T_Font_Table, Pool, R, Image, Words, Texts, Store, Where, F);
      Result := Settle (R);
      if Result /= Decoded then
         return;
      end if;
      for K in First .. Count (Where, T_Font) - 1 loop
         pragma Loop_Invariant (Valid (Pool, R) and then R.Lo = Lo and then R.Len = Len and then K < Count (Where, T_Font));
         exit when not R.Ok;
         Font := Load (Store, Where, T_Font, K);
         if Field_Of (Font, T_Font, Font_Slot (F_Name_Offset)) /= 0 then
            if Big (Field_Of (Font, T_Font, Font_Slot (F_Name_Offset))) /= R.At_Pos then
               R.Ok := False;
            else
               Get_Int (Pool, R, Byte, Size);
               Take (R, Big (Size), Name);
               Set_Span_Field (Font, T_Font, Font_Slot (F_Name), Name);
               Save (Store, Where, T_Font, K, Font);
            end if;
         end if;
      end loop;
      Result := Settle (R);
      if Result /= Decoded then
         return;
      end if;
      Name := (First => U32 (R.Lo + R.At_Pos), Len => U32 (Left (R)));
      Set_Span_Field (Image, T_Font_Table, Font_Table_Slot (F_Rest), Name);
      Push (Store, Where, T_Font_Table, Image, Row, Result);
   end Font_Table;

   procedure Crc_Check (Pool : Byte_Array; R : in out Reader; From : Big) with
     Pre  => Valid (Pool, R),
     Post => Valid (Pool, R) and then R.Lo = R'Old.Lo and then R.Len = R'Old.Len and then R.Room = R'Old.Room
   is
      Crc : U32;
   begin
      if not R.Ok or else From not in 0 .. R.At_Pos then
         R.Ok := False;
         return;
      end if;
      Lw.Imports.Crc32 (Pool, R.Lo + From, R.At_Pos - From, Crc);
      Expect (Pool, R, Crc, Be32);
   end Crc_Check;

   procedure Picture
     (Pool : Byte_Array; R : in out Reader; Section : U32; Words : in out Word_Array; Texts : in out Text_Array;
      Store : in out Byte_Array; Where : in out Region_Map; F : in out Fill; Row : out Big; Result : out Outcome)
   with
     Pre  => Valid (Pool, R) and then Fits_Out (Words, Texts, F),
     Post => Valid (Pool, R) and then R.Lo = R'Old.Lo and then R.Len = R'Old.Len
       and then Fits_Out (Words, Texts, F)
   is
      Is_Png  : Boolean;
      Lead    : U32;
      Image   : Row_Image;
      Head_At : Big;
      Stated  : U32;
      Kind    : U32;
      Data    : Span;
      Elem    : Row_Image;
      Type_At : Big;
      First   : constant Big := Count (Where, T_Picture_Chunk);
      Ended   : Boolean := False;
   begin
      Row := 0;
      Is_Png := Signature_At (Pool, R.Lo, R.Len, R.At_Pos, Png_Lead, Signature_Tail);
      Image := Blank_Of (T_Picture, Section, Form_Code (if Is_Png then Picture_Form'Pos (Png) else Picture_Form'Pos (Mng)));
      Lead := (if Is_Png then Png_Lead else Mng_Lead);
      Expect (Pool, R, Lead, Be32);
      Expect (Pool, R, Signature_Tail, Be32);
      Expect (Pool, R, (if Is_Png then Picture_Png_Head else Picture_Mng_Head), Be32);
      Head_At := R.At_Pos;
      Expect (Pool, R, (if Is_Png then Ihdr else Mhdr), Be32);
      Read ((if Is_Png then Png_Head else Mng_Head), T_Picture, Pool, R, Image, Words, Texts, Store, Where, F);
      Crc_Check (Pool, R, Head_At);
      for K in 0 .. R.Len loop
         pragma Loop_Invariant (Valid (Pool, R) and then R.Lo = R'Loop_Entry.Lo and then R.Len = R'Loop_Entry.Len
                                and then Fits_Out (Words, Texts, F));
         exit when not R.Ok or else Ended;
         Get_Int (Pool, R, Be32, Stated);
         Type_At := R.At_Pos;
         Get_Int (Pool, R, Be32, Kind);
         Take (R, Big (Stated), Data);
         Crc_Check (Pool, R, Type_At);
         if R.Ok then
            Elem := Blank;
            Set_Field (Elem, T_Picture_Chunk, Picture_Chunk_Slot (F_Type), Kind);
            Set_Span_Field (Elem, T_Picture_Chunk, Picture_Chunk_Slot (F_Data), Data);
            Add (T_Picture_Chunk, Elem, Words, Texts, Store, Where, F, R);
            Ended := Kind = (if Is_Png then Iend else Mend);
         end if;
      end loop;
      if R.Ok and then not Ended then
         R.Ok := False;
      end if;
      Result := Settle (R);
      if Result /= Decoded then
         return;
      end if;
      Set_Rows (Image, T_Picture, Picture_Slot (F_Chunks), First, Count (Where, T_Picture_Chunk) - First);
      Push (Store, Where, T_Picture, Image, Row, Result);
   end Picture;

   procedure Image_Section
     (Pool : Byte_Array; Lo, Len : Big; Section : U32; Words : in out Word_Array; Texts : in out Text_Array;
      Store : in out Byte_Array; Where : in out Region_Map; F : in out Fill; Row : out Big; Result : out Outcome)
   with
     Pre  => Pool'First = 0 and then Pool'Length <= U32_Last and then Fits (Pool'Length, Lo, Len)
       and then Fits_Out (Words, Texts, F),
     Post => Fits_Out (Words, Texts, F)
   is
      R      : Reader := (Lo => Lo, Len => Len, At_Pos => 0, Ok => True, Room => True);
      Image  : Row_Image := Blank_Of (T_Image, Section, Form_Code (Image_Form'Pos (Header_Form)));
      Gap    : Span;
      Pixels : Span;
      Pic    : Big;
      Size   : U64;
      Stated : U32;
      Png_Here, Png_Padded : Boolean;

      function Png_At (At_Offset : Big) return Boolean is (Signature_At (Pool, Lo, Len, At_Offset, Png_Lead, Signature_Tail))
      with Pre => Pool'First = 0 and then At_Offset in 0 .. Image_Padded_At and then Fits (Pool'Length, Lo, Len);
   begin
      Row := 0;
      Set_Field (Image, T_Image, Image_Slot (F_Picture), None);
      if Len = Image_Header_Len then
         Head_Of (Image_Short, T_Image, Pool, Lo, Len, Image, Words, Texts, Store, Where, F, Row, Result);
         return;
      end if;
      Read (Image_Long, T_Image, Pool, R, Image, Words, Texts, Store, Where, F);
      Result := Settle (R);
      if Result /= Decoded then
         return;
      end if;
      Png_Here := Png_At (Image_Png_At);
      Png_Padded := Png_At (Image_Padded_At);
      if Png_Here or else Png_Padded then
         Set_Field (Image, T_Image, Form_Slot,
                    Form_Code (Image_Form'Pos (if Png_Here then Png_Form else Padded_Png_Form)));
         Read ((if Png_Here then Lw.Declared_Layouts.Image_Gap else Lw.Declared_Layouts.Image_Padded_Gap), T_Image, Pool,
               R, Image, Words, Texts, Store, Where, F);
         if R.Ok then
            Picture (Pool, R, Section, Words, Texts, Store, Where, F, Pic, Result);
            if Result /= Decoded then
               return;
            end if;
            if Pic in 0 .. U32_Last then
               Set_Field (Image, T_Image, Image_Slot (F_Picture), U32 (Pic));
            end if;
         end if;
      else
         Set_Field (Image, T_Image, Form_Slot, Form_Code (Image_Form'Pos (Raster_Form)));
         Read (Lw.Declared_Layouts.Image_Gap, T_Image, Pool, R, Image, Words, Texts, Store, Where, F);
         Size := U64 (Field_Of (Image, T_Image, Image_Slot (F_Width))) * U64 (Field_Of (Image, T_Image, Image_Slot (F_Height)))
           * U64 (Field_Of (Image, T_Image, Image_Slot (F_Depth))) / Byte_Bits;
         Stated := Field_Of (Image, T_Image, Image_Slot (F_Pixel_Bytes));
         if Stated >= 2 ** 31 or else U64 (Stated) /= Size then
            R.Ok := False;
         else
            Take (R, Big (Stated), Pixels);
            Set_Span_Field (Image, T_Image, Image_Slot (F_Pixels), Pixels);
         end if;
      end if;
      Result := Settle (R);
      if Result /= Decoded then
         return;
      end if;
      Gap := (First => U32 (R.Lo + R.At_Pos), Len => U32 (Left (R)));
      Set_Span_Field (Image, T_Image, Image_Slot (F_Trailer), Gap);
      Push (Store, Where, T_Image, Image, Row, Result);
   end Image_Section;

   procedure Tag_Object
     (Pool : Byte_Array; R : in out Reader; Tags : out U32; Words : in out Word_Array; Texts : in out Text_Array;
      Store : in out Byte_Array; Where : in out Region_Map; F : in out Fill)
   with
     Pre  => Valid (Pool, R) and then Fits_Out (Words, Texts, F),
     Post => Valid (Pool, R) and then R.Lo = R'Old.Lo and then R.Len = R'Old.Len
       and then Fits_Out (Words, Texts, F) and then F.Words >= F'Old.Words
   is
      Elem  : Row_Image := Blank;
      Value : U32;
   begin
      Get_Int (Pool, R, Be32, Value);
      Set (Elem, Word_At (0), Value);
      if R.Ok then
         Add (T_Word, Elem, Words, Texts, Store, Where, F, R);
      end if;
      Get_Int (Pool, R, Be32, Tags);
      if R.Ok and then Big (Tags) > R.Len then
         R.Ok := False;
      end if;
      Elem := Blank;
      Set (Elem, Word_At (0), Tags);
      if R.Ok then
         Add (T_Word, Elem, Words, Texts, Store, Where, F, R);
      end if;
   end Tag_Object;

   procedure Tag_Entries
     (Pool : Byte_Array; R : in out Reader; Tags : U32; Frame : Framing; Words : in out Word_Array;
      Texts : in out Text_Array; Store : in out Byte_Array; Where : in out Region_Map; F : in out Fill)
   with
     Pre  => Valid (Pool, R) and then Fits_Out (Words, Texts, F),
     Post => Valid (Pool, R) and then R.Lo = R'Old.Lo and then R.Len = R'Old.Len
       and then Fits_Out (Words, Texts, F) and then F.Words >= F'Old.Words
   is
      Elem   : Row_Image;
      Value  : U32;
      Name   : Span;
      Body_S : Span;
   begin
      for J in 1 .. Big (Tags) loop
         pragma Loop_Invariant (Valid (Pool, R) and then R.Lo = R'Loop_Entry.Lo and then R.Len = R'Loop_Entry.Len
                                and then Fits_Out (Words, Texts, F)
                                and then F.Words >= F'Loop_Entry.Words);
         exit when not R.Ok;
         Get_Int (Pool, R, Be32, Value);
         Take (R, Big (Value), Name);
         Get_Int (Pool, R, Be32, Value);
         if Frame = Self_Length then
            if R.Ok and then Value < Word then
               R.Ok := False;
            end if;
            Take (R, Big (Value) - Word, Body_S);
         else
            Take (R, Big (Value), Body_S);
         end if;
         if R.Ok then
            Elem := Blank;
            Set_Span_Field (Elem, T_Tag_Entry, Tag_Entry_Slot (F_Name), Name);
            Set_Span_Field (Elem, T_Tag_Entry, Tag_Entry_Slot (F_Value), Body_S);
            Add (T_Tag_Entry, Elem, Words, Texts, Store, Where, F, R);
         end if;
      end loop;
   end Tag_Entries;

   procedure Tag_Store
     (Pool : Byte_Array; Lo, Len : Big; Section : U32; Diagram : Boolean; Version : Version_Context;
      Words : in out Word_Array; Texts : in out Text_Array; Store : in out Byte_Array; Where : in out Region_Map;
      F : in out Fill; Row : out Big; Result : out Outcome)
   with
     Pre  => Pool'First = 0 and then Pool'Length <= U32_Last and then Fits (Pool'Length, Lo, Len)
       and then Fits_Out (Words, Texts, F),
     Post => Fits_Out (Words, Texts, F)
   is
      R       : Reader := (Lo => Lo, Len => Len, At_Pos => 0, Ok => True, Room => True);
      Image   : Row_Image := Blank_Of (T_Tag_Store, Section,
                                       Form_Code (Tag_Store_Form'Pos (if Diagram then Diagram_Tags else Vi_Tags)));
      Frame   : Framing;
      N       : U32;
      Tags    : U32;
      Name    : Span;
      Words_0 : constant Big := F.Words;
      First   : constant Big := Count (Where, T_Tag_Entry);
   begin
      Row := 0;
      if not Version.Known then
         Result := Faulted;
         return;
      end if;
      Frame := Tag_Framing (Version.Value);
      if Frame = Bare or else (Frame = Length_Framed and then not Diagram) then
         Result := Needs_Walk;
         return;
      end if;
      Set_Field (Image, T_Tag_Store, Tag_Store_Slot (F_Framing), Form_Code (Framing'Pos (Frame)));
      Get_Int (Pool, R, Be32, N);
      if R.Ok and then Big (N) > Len then
         R.Ok := False;
      end if;
      for K in 1 .. (if R.Ok then Big (N) else 0) loop
         pragma Loop_Invariant (Valid (Pool, R) and then R.Lo = Lo and then R.Len = Len
                                and then Fits_Out (Words, Texts, F) and then F.Words >= Words_0);
         exit when not R.Ok;
         Tags := 1;
         if Diagram then
            Tag_Object (Pool, R, Tags, Words, Texts, Store, Where, F);
         end if;
         if R.Ok then
            Tag_Entries (Pool, R, Tags, Frame, Words, Texts, Store, Where, F);
         end if;
      end loop;
      Result := Settle (R);
      if Result /= Decoded then
         return;
      end if;
      Set_Rows (Image, T_Tag_Store, Tag_Store_Slot (F_Objects), Words_0, F.Words - Words_0);
      Set_Rows (Image, T_Tag_Store, Tag_Store_Slot (F_Entries), First, Count (Where, T_Tag_Entry) - First);
      Name := (First => U32 (R.Lo + R.At_Pos), Len => U32 (Left (R)));
      Set_Span_Field (Image, T_Tag_Store, Tag_Store_Slot (F_Rest), Name);
      Push (Store, Where, T_Tag_Store, Image, Row, Result);
   end Tag_Store;

   type Bitmap_Record is record
      Kind      : U32;
      Words     : Big;
      Info_Word : Big;
   end record;

   Bit_Blt        : constant Bitmap_Record := (Kind => 76, Words => 23, Info_Word => 19);
   Stretch_Dibits : constant Bitmap_Record := (Kind => 81, Words => 18, Info_Word => 10);
   No_Bitmap      : constant Bitmap_Record := (Kind => 0, Words => 0, Info_Word => 0);

   function Bitmap_Of (Kind : U32) return Bitmap_Record is
     (if Kind = Bit_Blt.Kind then Bit_Blt elsif Kind = Stretch_Dibits.Kind then Stretch_Dibits else No_Bitmap);

   procedure Metafile_Bitmap
     (Pool : Byte_Array; Part : Span; Kind : U32; Elem : in out Row_Image; Words : in out Word_Array;
      Texts : in out Text_Array; Store : in out Byte_Array; Where : in out Region_Map; F : in out Fill;
      R : in out Reader)
   with
     Pre  => Pool'First = 0 and then Pool'Length <= U32_Last and then Fits_Out (Words, Texts, F),
     Post => Fits_Out (Words, Texts, F) and then R.Lo = R'Old.Lo and then R.Len = R'Old.Len
       and then R.At_Pos = R'Old.At_Pos
   is
      B        : constant Bitmap_Record := Bitmap_Of (Kind);
      First    : constant Length := F.Words;
      P        : Reader;
      Info_At  : U32;
      Info_Len : U32;
      Bits_At  : U32;
      Bits_Len : U32;
      Fixed    : constant Big := Emf_Record_Head + B.Words * Word;
      Size     : constant Big := Emf_Record_Head + Big (Part.Len);
      Value    : U32;
      Item     : Row_Image;
   begin
      Set_Span_Field (Elem, T_Metafile_Record, Metafile_Record_Slot (F_Parameters), Part);
      Set_Rows (Elem, T_Metafile_Record, Metafile_Record_Slot (F_Words), First, 0);
      if B.Words = 0 or else Big (Part.Len) < B.Words * Word or else not Fits (Pool'Length, Big (Part.First), Big (Part.Len))
      then
         return;
      end if;
      P := (Lo => Big (Part.First), Len => Big (Part.Len), At_Pos => B.Info_Word * Word, Ok => True, Room => True);
      Get_Int (Pool, P, Le32, Info_At);
      Get_Int (Pool, P, Le32, Info_Len);
      Get_Int (Pool, P, Le32, Bits_At);
      Get_Int (Pool, P, Le32, Bits_Len);
      if not P.Ok
        or else (if Info_Len = 0 and then Bits_Len = 0 then Size /= Fixed
                 else Big (Info_At) /= Fixed or else Big (Bits_At) /= Big (Info_At) + Big (Info_Len)
                   or else Size /= Big (Bits_At) + Big (Bits_Len))
      then
         return;
      end if;
      P.At_Pos := 0;
      for K in 1 .. B.Words loop
         pragma Loop_Invariant (Fits_Out (Words, Texts, F) and then Valid (Pool, P) and then R.Lo = R'Loop_Entry.Lo
                                and then R.Len = R'Loop_Entry.Len and then R.At_Pos = R'Loop_Entry.At_Pos);
         Get_Int (Pool, P, Le32, Value);
         Item := Blank;
         Set (Item, Word_At (0), Value);
         Add (T_Word, Item, Words, Texts, Store, Where, F, R);
      end loop;
      Set_Rows (Elem, T_Metafile_Record, Metafile_Record_Slot (F_Words), First, F.Words - First);
      Set_Span_Field (Elem, T_Metafile_Record, Metafile_Record_Slot (F_Bitmap_Info),
                      (if Info_Len = 0 then Empty else (First => Part.First + U32 (B.Words * Word), Len => Info_Len)));
      Set_Span_Field (Elem, T_Metafile_Record, Metafile_Record_Slot (F_Bits),
                      (if Bits_Len = 0 then Empty
                       else (First => Part.First + U32 (B.Words * Word) + Info_Len, Len => Bits_Len)));
      Set_Span_Field (Elem, T_Metafile_Record, Metafile_Record_Slot (F_Parameters), Empty);
   end Metafile_Bitmap;

   Emf_Comment_Kind        : constant := 70;
   Comment_Words           : constant := 7;
   Comment_Data_Head       : constant := 24;
   Comment_Gdic            : constant := 16#4349_4447#;
   Comment_Windows_Metafile : constant := 16#8000_0001#;

   procedure Metafile_Comment
     (Pool : Byte_Array; Part : Span; Elem : in out Row_Image; Words : in out Word_Array; Texts : in out Text_Array;
      Store : in out Byte_Array; Where : in out Region_Map; F : in out Fill; R : in out Reader)
   with
     Pre  => Pool'First = 0 and then Pool'Length <= U32_Last and then Fits_Out (Words, Texts, F),
     Post => Fits_Out (Words, Texts, F) and then R.Lo = R'Old.Lo and then R.Len = R'Old.Len
       and then R.At_Pos = R'Old.At_Pos
   is
      First         : constant Length := F.Words;
      P             : Reader;
      Data_Size     : U32;
      Identifier    : U32;
      Comment_Type  : U32;
      Metafile_Size : U32;
      Used          : Big;
      Value         : U32;
      Item          : Row_Image;
      Metafile_At   : Big;
   begin
      Set_Span_Field (Elem, T_Metafile_Record, Metafile_Record_Slot (F_Parameters), Part);
      Set_Rows (Elem, T_Metafile_Record, Metafile_Record_Slot (F_Words), First, 0);
      if Big (Part.Len) < Comment_Words * Word or else not Fits (Pool'Length, Big (Part.First), Big (Part.Len)) then
         return;
      end if;
      P := (Lo => Big (Part.First), Len => Big (Part.Len), At_Pos => 0, Ok => True, Room => True);
      Get_Int (Pool, P, Le32, Data_Size);
      Get_Int (Pool, P, Le32, Identifier);
      Get_Int (Pool, P, Le32, Comment_Type);
      P.At_Pos := (Comment_Words - 1) * Word;
      Get_Int (Pool, P, Le32, Metafile_Size);
      Used := Word + Big (Data_Size);
      if not P.Ok or else Identifier /= Comment_Gdic or else Comment_Type /= Comment_Windows_Metafile
        or else Comment_Data_Head + Big (Metafile_Size) /= Big (Data_Size)
        or else Used > Big (Part.Len) or else Big (Part.Len) - Used >= Emf_Alignment
      then
         return;
      end if;
      P.At_Pos := 0;
      for K in 1 .. Comment_Words loop
         pragma Loop_Invariant (Fits_Out (Words, Texts, F) and then Valid (Pool, P) and then R.Lo = R'Loop_Entry.Lo
                                and then R.Len = R'Loop_Entry.Len and then R.At_Pos = R'Loop_Entry.At_Pos);
         Get_Int (Pool, P, Le32, Value);
         Item := Blank;
         Set (Item, Word_At (0), Value);
         Add (T_Word, Item, Words, Texts, Store, Where, F, R);
      end loop;
      Metafile_At := Big (Part.First) + Comment_Words * Word;
      Set_Rows (Elem, T_Metafile_Record, Metafile_Record_Slot (F_Words), First, F.Words - First);
      Set_Span_Field (Elem, T_Metafile_Record, Metafile_Record_Slot (F_Windows_Metafile),
                      (if Metafile_Size = 0 then Empty else (First => U32 (Metafile_At), Len => Metafile_Size)));
      Set_Span_Field (Elem, T_Metafile_Record, Metafile_Record_Slot (F_Parameters),
                      (if Big (Part.Len) = Comment_Words * Word + Big (Metafile_Size) then Empty
                       else (First => U32 (Metafile_At + Big (Metafile_Size)),
                             Len => U32 (Big (Part.Len) - Comment_Words * Word - Big (Metafile_Size)))));
   end Metafile_Comment;

   Emr_Set_Window_Extent     : constant := 9;
   Emr_Set_Window_Origin     : constant := 10;
   Emr_Set_Viewport_Extent   : constant := 11;
   Emr_Set_Map_Mode          : constant := 17;
   Emr_Set_Background_Mode   : constant := 18;
   Emr_Set_Fill_Mode         : constant := 19;
   Emr_Set_Raster_Operation  : constant := 20;
   Emr_Set_Text_Colour       : constant := 24;
   Emr_Set_Background_Colour : constant := 25;
   Emr_Select_Object         : constant := 37;
   Emr_Create_Pen            : constant := 38;
   Emr_Select_Palette        : constant := 48;
   Emr_Create_Palette        : constant := 49;
   Emr_Select_Clip_Region    : constant := 75;
   Palette_Version           : constant := 16#300#;
   Half_Range                : constant := 2 ** 16;
   End_Entries_At            : constant := Emf_Record_Head + 2 * Word;
   Region_Header             : constant := 32;
   Region_Rectangle          : constant := 16;
   Region_Count_At           : constant := 4 * Word;

   procedure Metafile_Words
     (Pool : Byte_Array; Part : Span; Kind : U32; Elem : in out Row_Image; Words : in out Word_Array;
      Texts : in out Text_Array; Store : in out Byte_Array; Where : in out Region_Map; F : in out Fill;
      R : in out Reader; Plain : out Boolean)
   with
     Pre  => Pool'First = 0 and then Pool'Length <= U32_Last and then Fits_Out (Words, Texts, F),
     Post => Fits_Out (Words, Texts, F) and then R.Lo = R'Old.Lo and then R.Len = R'Old.Len
       and then R.At_Pos = R'Old.At_Pos
   is
      First  : constant Length := F.Words;
      N      : constant Big := Big (Part.Len);
      P      : Reader;
      W0     : U32;
      W1     : U32;
      W2     : U32;
      W4     : U32;
      Last   : U32;
      Value  : U32;
      Item   : Row_Image;
   begin
      Plain := False;
      if N = 0 or else N mod Word /= 0 or else not Fits (Pool'Length, Big (Part.First), N) then
         return;
      end if;
      P := (Lo => Big (Part.First), Len => N, At_Pos => 0, Ok => True, Room => True);
      Get_Int (Pool, P, Le32, W0);
      Get_Int (Pool, P, Le32, W1);
      Get_Int (Pool, P, Le32, W2);
      P.At_Pos := (if N >= Region_Count_At then Region_Count_At else 0);
      Get_Int (Pool, P, Le32, W4);
      P.At_Pos := N - Word;
      Get_Int (Pool, P, Le32, Last);
      Plain :=
        (case Kind is
           when Emr_Set_Window_Extent | Emr_Set_Window_Origin | Emr_Set_Viewport_Extent => N = 2 * Word,
           when Emr_Set_Map_Mode | Emr_Set_Background_Mode | Emr_Set_Fill_Mode | Emr_Set_Raster_Operation
              | Emr_Set_Text_Colour | Emr_Set_Background_Colour | Emr_Select_Object | Emr_Select_Palette => N = Word,
           when Emr_Create_Pen => N = 5 * Word,
           when Emr_Create_Palette =>
             N >= 2 * Word and then W1 mod Half_Range = Palette_Version
               and then N = 2 * Word + Big (W1 / Half_Range) * Word,
           when Emf_End_Type =>
             N >= 3 * Word and then W1 = End_Entries_At and then N = 3 * Word + Big (W0) * Word
               and then Big (Last) = Emf_Record_Head + N,
           when Emr_Select_Clip_Region =>
             N >= 2 * Word and then N = 2 * Word + Big (W0)
               and then (W0 = 0 or else (N >= 2 * Word + Region_Header and then W2 = Region_Header
                                         and then Big (W0) = Region_Header + Big (W4) * Region_Rectangle)),
           when others => False);
      if not Plain then
         return;
      end if;
      P.At_Pos := 0;
      P.Ok := True;
      for K in 1 .. N / Word loop
         pragma Loop_Invariant (Fits_Out (Words, Texts, F) and then Valid (Pool, P) and then R.Lo = R'Loop_Entry.Lo
                                and then R.Len = R'Loop_Entry.Len and then R.At_Pos = R'Loop_Entry.At_Pos);
         Get_Int (Pool, P, Le32, Value);
         Item := Blank;
         Set (Item, Word_At (0), Value);
         Add (T_Word, Item, Words, Texts, Store, Where, F, R);
      end loop;
      Set_Rows (Elem, T_Metafile_Record, Metafile_Record_Slot (F_Words), First, F.Words - First);
      Set_Span_Field (Elem, T_Metafile_Record, Metafile_Record_Slot (F_Parameters), Empty);
   end Metafile_Words;

   procedure Metafile
     (Pool : Byte_Array; Lo, Len : Big; Section : U32; Words : in out Word_Array; Texts : in out Text_Array;
      Store : in out Byte_Array; Where : in out Region_Map; F : in out Fill; Row : out Big; Result : out Outcome)
   with
     Pre  => Pool'First = 0 and then Pool'Length <= U32_Last and then Fits (Pool'Length, Lo, Len)
       and then Fits_Out (Words, Texts, F),
     Post => Fits_Out (Words, Texts, F)
   is
      R      : Reader := (Lo => Lo, Len => Len, At_Pos => 0, Ok => True, Room => True);
      Image  : Row_Image := Blank_Of (T_Metafile, Section, 0);
      Size   : U32;
      Kind   : U32;
      Part   : Span;
      Elem   : Row_Image;
      First  : constant Big := Count (Where, T_Metafile_Record);
      Ended  : Boolean := False;
      Plain  : Boolean;
   begin
      Row := 0;
      Expect (Pool, R, Emf_Header_Type, Le32);
      Get_Int (Pool, R, Le32, Size);
      if R.Ok and then (Size < Emf_Fixed_Head or else Size mod Emf_Alignment /= 0 or else Big (Size) > Len) then
         R.Ok := False;
      end if;
      Read (Metafile_Head, T_Metafile, Pool, R, Image, Words, Texts, Store, Where, F);
      if R.Ok then
         Take (R, Big (Size) - Emf_Fixed_Head, Part);
         Set_Span_Field (Image, T_Metafile, Metafile_Slot (F_Header_Rest), Part);
      end if;
      for K in 0 .. Len loop
         pragma Loop_Invariant (Valid (Pool, R) and then R.Lo = Lo and then R.Len = Len
                                and then Fits_Out (Words, Texts, F));
         exit when not R.Ok or else Ended;
         Get_Int (Pool, R, Le32, Kind);
         Get_Int (Pool, R, Le32, Size);
         if R.Ok and then (Size < Emf_Record_Head or else Size mod Emf_Alignment /= 0) then
            R.Ok := False;
         end if;
         Take (R, Big (Size) - Emf_Record_Head, Part);
         if R.Ok then
            Elem := Blank;
            Set_Field (Elem, T_Metafile_Record, Metafile_Record_Slot (F_Type), Kind);
            if Kind = Emf_Comment_Kind then
               Metafile_Comment (Pool, Part, Elem, Words, Texts, Store, Where, F, R);
            else
               Metafile_Words (Pool, Part, Kind, Elem, Words, Texts, Store, Where, F, R, Plain);
               if not Plain then
                  Metafile_Bitmap (Pool, Part, Kind, Elem, Words, Texts, Store, Where, F, R);
               end if;
            end if;
            Add (T_Metafile_Record, Elem, Words, Texts, Store, Where, F, R);
            Ended := Kind = Emf_End_Type;
         end if;
      end loop;
      if R.Ok and then not Ended then
         R.Ok := False;
      end if;
      Result := Settle (R);
      if Result /= Decoded then
         return;
      end if;
      Part := (First => U32 (R.Lo + R.At_Pos), Len => U32 (Left (R)));
      Set_Span_Field (Image, T_Metafile, Metafile_Slot (F_Rest), Part);
      Set_Rows (Image, T_Metafile, Metafile_Slot (F_Records), First, Count (Where, T_Metafile_Record) - First);
      Push (Store, Where, T_Metafile, Image, Row, Result);
   end Metafile;

   procedure Type_Ref
     (Pool : Byte_Array; Lo, Len : Big; Section, Tag : U32; Version : Version_Context; Store : in out Byte_Array;
      Where : in out Region_Map; Row : out Big; Result : out Outcome; Inline : out Boolean)
   with
     Pre  => Pool'First = 0 and then Pool'Length <= U32_Last and then Fits (Pool'Length, Lo, Len)
   is
      Image : Row_Image := Blank_Of (T_Type_Ref, Section, Form_Code (Type_Ref_Form'Pos (Index_Form)));
      Rest  : Span;
   begin
      Row := 0;
      Inline := False;
      Set_Field (Image, T_Type_Ref, Type_Ref_Slot (F_Pool), None);
      if Len = Half then
         Set_Field (Image, T_Type_Ref, Type_Ref_Slot (F_Index), U32 (Pool (Lo)) * U8_Modulus + U32 (Pool (Lo + 1)));
         Push (Store, Where, T_Type_Ref, Image, Row, Result);
      elsif Len >= Half and then Big (Pool (Lo)) * U8_Modulus + Big (Pool (Lo + 1)) = Len then
         Set_Field (Image, T_Type_Ref, Form_Slot, Form_Code (Type_Ref_Form'Pos (Prefixed_Form)));
         Rest := (First => U32 (Lo + Half), Len => U32 (Len - Half));
         Set_Span_Field (Image, T_Type_Ref, Type_Ref_Slot (F_Rest), Rest);
         Push (Store, Where, T_Type_Ref, Image, Row, Result);
      elsif Tag = Cpd2 or else not Version.Known then
         Result := Faulted;
      else
         Inline := (Version.Value and Version_Mask) < Version_8_6;
         Result := Needs_Pool;
      end if;
   end Type_Ref;

   Code_Fixup_Len   : constant := 12;
   Code_List_Head   : constant := 8;
   Code_Table_Zeros : constant := 8;

   function Code_Padding (Len : Big) return Big is ((Word - Len mod Word) mod Word) with
     Pre  => Len >= 0,
     Post => Code_Padding'Result in 0 .. Word - 1;

   procedure Code_Fixups
     (Pool : Byte_Array; T : in out Reader; Words : in out Word_Array; Texts : in out Text_Array;
      Store : in out Byte_Array; Where : in out Region_Map; F : in out Fill; First : out Big)
   with
     Pre  => Valid (Pool, T) and then Fits_Out (Words, Texts, F),
     Post => Valid (Pool, T) and then T.Lo = T'Old.Lo and then T.Len = T'Old.Len and then Fits_Out (Words, Texts, F)
       and then First in 0 .. U32_Last
   is
      N    : U32;
      Elem : Row_Image;
   begin
      First := Count (Where, T_Code_Fixup);
      Get_Int (Pool, T, Le32, N);
      if T.Ok and then Big (N) > Left (T) / Code_Fixup_Len then
         T.Ok := False;
      end if;
      for K in 1 .. (if T.Ok then Big (N) else 0) loop
         pragma Loop_Invariant (Valid (Pool, T) and then T.Lo = T'Loop_Entry.Lo and then T.Len = T'Loop_Entry.Len
                                and then Fits_Out (Words, Texts, F));
         exit when not T.Ok;
         Elem := Blank;
         Read (Code_Fixup, T_Code_Fixup, Pool, T, Elem, Words, Texts, Store, Where, F);
         if T.Ok then
            Add (T_Code_Fixup, Elem, Words, Texts, Store, Where, F, T);
         end if;
      end loop;
   end Code_Fixups;

   procedure Code_Region_Rows
     (Pool : Byte_Array; R, T : in out Reader; Regions : U32; Image : in out Row_Image; Words : in out Word_Array;
      Texts : in out Text_Array; Store : in out Byte_Array; Where : in out Region_Map; F : in out Fill)
   with
     Pre  => Valid (Pool, R) and then Valid (Pool, T) and then Fits_Out (Words, Texts, F),
     Post => Valid (Pool, R) and then Valid (Pool, T) and then R.Lo = R'Old.Lo and then R.Len = R'Old.Len
       and then T.Lo = T'Old.Lo and then T.Len = T'Old.Len and then Fits_Out (Words, Texts, F)
   is
      Table_At : constant U32 := Field_Of (Image, T_Code, Code_Slot (F_Table_At));
      Start    : U32;
      Stop     : U32;
      Peek     : Reader;
      Part     : Span;
      Elem     : Row_Image;
   begin
      for K in 1 .. (if T.Ok then Big (Regions) else 0) loop
         pragma Loop_Invariant (Valid (Pool, R) and then Valid (Pool, T) and then R.Lo = R'Loop_Entry.Lo
                                and then R.Len = R'Loop_Entry.Len and then T.Lo = T'Loop_Entry.Lo
                                and then T.Len = T'Loop_Entry.Len and then Fits_Out (Words, Texts, F));
         exit when not T.Ok or else not R.Ok;
         Get_Int (Pool, T, Le32, Start);
         Stop := Table_At;
         if K < Big (Regions) then
            Peek := T;
            Get_Int (Pool, Peek, Le32, Stop);
            T.Ok := T.Ok and then Peek.Ok;
         end if;
         if K = 1 then
            if Big (Start) < R.At_Pos or else Big (Start) > R.Len then
               T.Ok := False;
            else
               Set_Field (Image, T_Code, Code_Slot (F_Fill), U32 (Big (Start) - R.At_Pos));
               Skip_Zeros (Pool, R, Big (Start) - R.At_Pos);
            end if;
         end if;
         if Big (Start) /= R.At_Pos or else Stop < Start or else Stop > Table_At then
            T.Ok := False;
         end if;
         if T.Ok then
            Take (R, Big (Stop - Start), Part);
            Elem := Blank;
            Set_Field (Elem, T_Code_Region, Code_Region_Slot (F_Offset), Start);
            Set_Span_Field (Elem, T_Code_Region, Code_Region_Slot (F_Bytes), Part);
            if R.Ok then
               Add (T_Code_Region, Elem, Words, Texts, Store, Where, F, T);
            end if;
         end if;
      end loop;
      if not R.Ok then
         T.Ok := False;
      end if;
   end Code_Region_Rows;

   procedure Code_Imports
     (Pool : Byte_Array; T : in out Reader; Imports : U32; Words : in out Word_Array; Texts : in out Text_Array;
      Store : in out Byte_Array; Where : in out Region_Map; F : in out Fill)
   with
     Pre  => Valid (Pool, T) and then Fits_Out (Words, Texts, F),
     Post => Valid (Pool, T) and then T.Lo = T'Old.Lo and then T.Len = T'Old.Len and then Fits_Out (Words, Texts, F)
   is
      Elem  : Row_Image;
      First : Big;
   begin
      for K in 1 .. (if T.Ok then Big (Imports) else 0) loop
         pragma Loop_Invariant (Valid (Pool, T) and then T.Lo = T'Loop_Entry.Lo and then T.Len = T'Loop_Entry.Len
                                and then Fits_Out (Words, Texts, F));
         exit when not T.Ok;
         Elem := Blank;
         Read (Code_Import_Head, T_Code_Import, Pool, T, Elem, Words, Texts, Store, Where, F);
         Code_Fixups (Pool, T, Words, Texts, Store, Where, F, First);
         Set_Rows (Elem, T_Code_Import, Code_Import_Slot (F_Fixups), First, Count (Where, T_Code_Fixup) - First);
         if T.Ok then
            Add (T_Code_Import, Elem, Words, Texts, Store, Where, F, T);
         end if;
      end loop;
   end Code_Imports;

   procedure Code_Lists
     (Pool : Byte_Array; T : in out Reader; First : Big; Regions : U32; Words : in out Word_Array;
      Texts : in out Text_Array; Store : in out Byte_Array; Where : in out Region_Map; F : in out Fill)
   with
     Pre  => Valid (Pool, T) and then Fits_Out (Words, Texts, F) and then First in 0 .. U32_Last,
     Post => Valid (Pool, T) and then T.Lo = T'Old.Lo and then T.Len = T'Old.Len and then Fits_Out (Words, Texts, F)
   is
      Elem   : Row_Image;
      Fixups : Big;
   begin
      for K in 0 .. (if T.Ok then Big (Regions) - 1 else -1) loop
         pragma Loop_Invariant (Valid (Pool, T) and then T.Lo = T'Loop_Entry.Lo and then T.Len = T'Loop_Entry.Len
                                and then Fits_Out (Words, Texts, F));
         exit when not T.Ok;
         if First + K >= Count (Where, T_Code_Region) then
            T.Ok := False;
            exit;
         end if;
         Elem := Load (Store, Where, T_Code_Region, First + K);
         Expect (Pool, T, Field_Of (Elem, T_Code_Region, Code_Region_Slot (F_Offset)), Le32);
         Code_Fixups (Pool, T, Words, Texts, Store, Where, F, Fixups);
         Set_Rows (Elem, T_Code_Region, Code_Region_Slot (F_Fixups), Fixups, Count (Where, T_Code_Fixup) - Fixups);
         Save (Store, Where, T_Code_Region, First + K, Elem);
      end loop;
   end Code_Lists;

   procedure Code_Texts
     (Pool : Byte_Array; T : in out Reader; Image : in out Row_Image; Words : in out Word_Array;
      Texts : in out Text_Array; Store : in out Byte_Array; Where : in out Region_Map; F : in out Fill)
   with
     Pre  => Valid (Pool, T) and then Fits_Out (Words, Texts, F),
     Post => Valid (Pool, T) and then T.Lo = T'Old.Lo and then T.Len = T'Old.Len and then Fits_Out (Words, Texts, F)
   is
      First : constant Length := F.Texts;
      Value : U32;
      N     : U32;
      Part  : Span;
      Elem  : Row_Image;
   begin
      Get_Int (Pool, T, Le32, N);
      if T.Ok and then Big (N) > Left (T) / Word then
         T.Ok := False;
      end if;
      for K in 1 .. (if T.Ok then Big (N) else 0) loop
         pragma Loop_Invariant (Valid (Pool, T) and then T.Lo = T'Loop_Entry.Lo and then T.Len = T'Loop_Entry.Len
                                and then Fits_Out (Words, Texts, F));
         exit when not T.Ok;
         Get_Int (Pool, T, Le32, Value);
         Take (T, Big (Value), Part);
         Skip_Zeros (Pool, T, Code_Padding (Big (Value)));
         if T.Ok then
            Elem := Blank;
            Set_Span (Elem, 0, Part);
            Add (T_Text, Elem, Words, Texts, Store, Where, F, T);
         end if;
      end loop;
      Set_Rows (Image, T_Code, Code_Slot (F_Texts), First, F.Texts - First);
      if T.Ok and then T.At_Pos /= T.Len then
         T.Ok := False;
      end if;
   end Code_Texts;

   procedure Code_Trailer
     (Pool : Byte_Array; T : in out Reader; Width : Big; Trailer : U32; Image : in out Row_Image;
      Words : in out Word_Array; Texts : in out Text_Array; Store : in out Byte_Array; Where : in out Region_Map;
      F : in out Fill)
   with
     Pre  => Valid (Pool, T) and then Fits_Out (Words, Texts, F) and then Width in Word .. 2 * Word,
     Post => Valid (Pool, T) and then T.Lo = T'Old.Lo and then T.Len = T'Old.Len and then Fits_Out (Words, Texts, F)
   is
      Value : U32;
   begin
      if T.Ok and then T.At_Pos /= Big (Trailer) then
         T.Ok := False;
      end if;
      Expect (Pool, T, Code_Trailer_Magic, Be32);
      Get_Int (Pool, T, Le32, Value);
      Set_Field (Image, T_Code, Code_Slot (F_Trailer_Unknown4), Value);
      Skip_Zeros (Pool, T, 2 * Width);
      Expect (Pool, T, Trailer, Le32);
      Skip_Zeros (Pool, T, Width - Word);
      Code_Texts (Pool, T, Image, Words, Texts, Store, Where, F);
   end Code_Trailer;

   procedure Code_Body
     (Pool : Byte_Array; R : in out Reader; Width : Big; Image : in out Row_Image; Words : in out Word_Array;
      Texts : in out Text_Array; Store : in out Byte_Array; Where : in out Region_Map; F : in out Fill)
   with
     Pre  => Valid (Pool, R) and then Fits_Out (Words, Texts, F) and then Width in Word .. 2 * Word,
     Post => Valid (Pool, R) and then R.Lo = R'Old.Lo and then R.Len = R'Old.Len and then Fits_Out (Words, Texts, F)
   is
      Table_At : constant Big := Big (Field_Of (Image, T_Code, Code_Slot (F_Table_At)));
      Trailer  : U32;
      Imports  : U32;
      Regions  : U32;
      T        : Reader;
      Regions_First : constant Big := Count (Where, T_Code_Region);
      Imports_First : constant Big := Count (Where, T_Code_Import);
   begin
      Read (Code_Words, T_Code, Pool, R, Image, Words, Texts, Store, Where, F);
      Skip_Zeros (Pool, R, Width);
      Get_Int (Pool, R, Le32, Trailer);
      Skip_Zeros (Pool, R, Width - Word);
      if not R.Ok or else Table_At < R.At_Pos or else Table_At > R.Len or else Regions_First > U32_Last then
         R.Ok := False;
         return;
      end if;
      T := (Lo => R.Lo, Len => R.Len, At_Pos => Table_At, Ok => True, Room => R.Room);
      Expect (Pool, T, Code_Table_Mark, Le32);
      Get_Int (Pool, T, Le32, Imports);
      Get_Int (Pool, T, Le32, Regions);
      Skip_Zeros (Pool, T, Code_Table_Zeros);
      if T.Ok and then (Regions = 0 or else Big (Regions) > Left (T) / Word
                        or else Big (Imports) > Left (T) / Code_List_Head)
      then
         T.Ok := False;
      end if;
      Code_Region_Rows (Pool, R, T, Regions, Image, Words, Texts, Store, Where, F);
      Set_Rows (Image, T_Code, Code_Slot (F_Regions), Regions_First, Count (Where, T_Code_Region) - Regions_First);
      Code_Imports (Pool, T, Imports, Words, Texts, Store, Where, F);
      Set_Rows (Image, T_Code, Code_Slot (F_Imports), Imports_First, Count (Where, T_Code_Import) - Imports_First);
      Code_Lists (Pool, T, Regions_First, Regions, Words, Texts, Store, Where, F);
      Code_Trailer (Pool, T, Width, Trailer, Image, Words, Texts, Store, Where, F);
      R.Ok := R.Ok and then T.Ok;
      R.Room := R.Room and then T.Room;
      if R.Ok then
         R.At_Pos := R.Len;
         Set_Field (Image, T_Code, Form_Slot, Form_Code (Code_Form'Pos (Regions_Code)));
      end if;
   end Code_Body;

   Code_Entry_Len : constant := 8;
   Code_Half      : constant := 2;

   procedure Code_Entries (Pool : Byte_Array; R : in out Reader; Trailer : Big; Image : in out Row_Image) with
     Pre  => Valid (Pool, R),
     Post => Valid (Pool, R) and then R.Lo = R'Old.Lo and then R.Len = R'Old.Len and then R.Room = R'Old.Room
   is
      Start  : constant Big := R.At_Pos;
      Offset : U32;
      Closed : Boolean := False;
   begin
      for K in 0 .. Left (R) / Code_Entry_Len loop
         pragma Loop_Invariant (Valid (Pool, R) and then R.Lo = R'Loop_Entry.Lo and then R.Len = R'Loop_Entry.Len
                                and then R.Room = R'Loop_Entry.Room);
         exit when not R.Ok or else Closed;
         if R.At_Pos >= Trailer then
            R.Ok := False;
         end if;
         Get_Int (Pool, R, Le32, Offset);
         Skip (R, Word);
         Closed := Offset = Code_List_Close;
      end loop;
      if not Closed or else R.At_Pos > Trailer or else R.At_Pos < Start then
         R.Ok := False;
      end if;
      if R.Ok then
         Set_Span_Field (Image, T_Code, Code_Slot (F_Entries), (First => U32 (R.Lo + Start), Len => U32 (R.At_Pos - Start)));
      end if;
   end Code_Entries;

   procedure Code_Pages (Pool : Byte_Array; R : in out Reader; Trailer : Big; Image : in out Row_Image) with
     Pre  => Valid (Pool, R),
     Post => Valid (Pool, R) and then R.Lo = R'Old.Lo and then R.Len = R'Old.Len and then R.Room = R'Old.Room
       and then (if R.Ok then R.At_Pos <= Trailer)
   is
      Start : constant Big := R.At_Pos;
      Pages : U32;
      N     : U32;
   begin
      Get_Int (Pool, R, Le16, Pages);
      for K in 1 .. (if R.Ok then Big (Pages) else 0) loop
         pragma Loop_Invariant (Valid (Pool, R) and then R.Lo = R'Loop_Entry.Lo and then R.Len = R'Loop_Entry.Len
                                and then R.Room = R'Loop_Entry.Room);
         exit when not R.Ok;
         Get_Int (Pool, R, Le16, N);
         Skip (R, Code_Half * Big (N));
      end loop;
      if R.At_Pos > Trailer or else R.At_Pos < Start then
         R.Ok := False;
      end if;
      if R.Ok then
         Set_Span_Field (Image, T_Code, Code_Slot (F_Pages), (First => U32 (R.Lo + Start), Len => U32 (R.At_Pos - Start)));
      end if;
   end Code_Pages;

   procedure Code_Trailer_Fill (Pool : Byte_Array; R : in out Reader; Trailer : Big; Image : in out Row_Image) with
     Pre  => Valid (Pool, R),
     Post => Valid (Pool, R) and then R.Lo = R'Old.Lo and then R.Len = R'Old.Len and then R.Room = R'Old.Room
   is
      Start : constant Big := R.At_Pos;
      Value : U32 := 0;
   begin
      for K in 0 .. Left (R) / Word loop
         pragma Loop_Invariant (Valid (Pool, R) and then R.Lo = R'Loop_Entry.Lo and then R.Len = R'Loop_Entry.Len
                                and then R.Room = R'Loop_Entry.Room);
         exit when not R.Ok or else Value /= 0;
         Get_Int (Pool, R, Le32, Value);
      end loop;
      if Big (Value) /= Trailer then
         R.Ok := False;
      end if;
      if R.Ok and then R.At_Pos >= Start + Word then
         Set_Field (Image, T_Code, Code_Slot (F_Trailer_Fill), U32 (R.At_Pos - Word - Start));
      else
         R.Ok := False;
      end if;
   end Code_Trailer_Fill;

   procedure Code_List_Region
     (Pool : Byte_Array; R : in out Reader; Image : in out Row_Image; Words : in out Word_Array;
      Texts : in out Text_Array; Store : in out Byte_Array; Where : in out Region_Map; F : in out Fill)
   with
     Pre  => Valid (Pool, R) and then Fits_Out (Words, Texts, F),
     Post => Valid (Pool, R) and then R.Lo = R'Old.Lo and then R.Len = R'Old.Len and then Fits_Out (Words, Texts, F)
   is
      Table_At : constant Big := Big (Field_Of (Image, T_Code, Code_Slot (F_Table_At)));
      First    : constant Big := Count (Where, T_Code_Region);
      Start    : constant Big := R.At_Pos;
      Part     : Span;
      Elem     : Row_Image := Blank;
   begin
      Take (R, Table_At - Start, Part);
      Set_Field (Elem, T_Code_Region, Code_Region_Slot (F_Offset), U32 (Start));
      Set_Span_Field (Elem, T_Code_Region, Code_Region_Slot (F_Bytes), Part);
      if R.Ok then
         Add (T_Code_Region, Elem, Words, Texts, Store, Where, F, R);
      end if;
      Set_Rows (Image, T_Code, Code_Slot (F_Regions), First, Count (Where, T_Code_Region) - First);
   end Code_List_Region;

   procedure Code_List_Body
     (Pool : Byte_Array; R : in out Reader; Width : Big; Image : in out Row_Image; Words : in out Word_Array;
      Texts : in out Text_Array; Store : in out Byte_Array; Where : in out Region_Map; F : in out Fill)
   with
     Pre  => Valid (Pool, R) and then Fits_Out (Words, Texts, F) and then Width in Word .. 2 * Word,
     Post => Valid (Pool, R) and then R.Lo = R'Old.Lo and then R.Len = R'Old.Len and then Fits_Out (Words, Texts, F)
   is
      Table_At : constant Big := Big (Field_Of (Image, T_Code, Code_Slot (F_Table_At)));
      Trailer  : U32;
      Value    : U32;
   begin
      if (Field_Of (Image, T_Code, Code_Slot (F_Unknown12)) and Code_Words_Flag) /= 0 then
         Read (Code_Words, T_Code, Pool, R, Image, Words, Texts, Store, Where, F);
      end if;
      Skip_Zeros (Pool, R, Width);
      Get_Int (Pool, R, Le32, Trailer);
      Skip_Zeros (Pool, R, Width - Word);
      if not R.Ok or else Table_At <= R.At_Pos or else Table_At > Big (Trailer) or else Big (Trailer) > R.Len then
         R.Ok := False;
         return;
      end if;
      Set_Field (Image, T_Code, Form_Slot, Form_Code (Code_Form'Pos (Lists_Code)));
      Code_List_Region (Pool, R, Image, Words, Texts, Store, Where, F);
      Code_Entries (Pool, R, Big (Trailer), Image);
      Skip_Zeros (Pool, R, Width);
      Code_Pages (Pool, R, Big (Trailer), Image);
      if not R.Ok then
         return;
      end if;
      Set_Field (Image, T_Code, Code_Slot (F_Fill), U32 (Big (Trailer) - R.At_Pos));
      Skip_Zeros (Pool, R, Big (Trailer) - R.At_Pos);
      Expect (Pool, R, Code_Trailer_Magic, Be32);
      Get_Int (Pool, R, Le32, Value);
      Set_Field (Image, T_Code, Code_Slot (F_Trailer_Unknown4), Value);
      Code_Trailer_Fill (Pool, R, Big (Trailer), Image);
      Skip_Zeros (Pool, R, Width - Word);
      if R.Ok and then R.At_Pos /= R.Len then
         Set_Field (Image, T_Code, Code_Slot (F_Counted), Code_Counted);
         Code_Texts (Pool, R, Image, Words, Texts, Store, Where, F);
      else
         Set_Rows (Image, T_Code, Code_Slot (F_Texts), F.Texts, 0);
      end if;
   end Code_List_Body;

   procedure Code_Section
     (Pool : Byte_Array; Lo, Len : Big; Section : U32; Words : in out Word_Array; Texts : in out Text_Array;
      Store : in out Byte_Array; Where : in out Region_Map; F : in out Fill; Row : out Big; Result : out Outcome)
   with
     Pre  => Pool'First = 0 and then Pool'Length <= U32_Last and then Fits (Pool'Length, Lo, Len)
       and then Fits_Out (Words, Texts, F),
     Post => Fits_Out (Words, Texts, F)
   is
      R      : Reader := (Lo => Lo, Len => Len, At_Pos => 0, Ok => True, Room => True);
      Image  : Row_Image := Blank_Of (T_Code, Section, Form_Code (Code_Form'Pos (Image_Code)));
      Headed : Row_Image;
      Width  : Big;
      At_Head : Big;
      Part   : Span;
      Kept   : constant array (T_Code_Region .. T_Code_Fixup) of Big :=
        [Count (Where, T_Code_Region), Count (Where, T_Code_Import), Count (Where, T_Code_Fixup)];
      Kept_Texts : constant Length := F.Texts;
   begin
      Row := 0;
      Read (Code_Head, T_Code, Pool, R, Image, Words, Texts, Store, Where, F);
      Width := Width_Of (Field_Of (Image, T_Code, Code_Slot (F_Architecture)));
      if R.Ok and then Width > 0 then
         Headed := Image;
         At_Head := R.At_Pos;
         for Form in Regions_Code .. Lists_Code loop
            pragma Loop_Invariant (Fits_Out (Words, Texts, F) and then Valid (Pool, R) and then R.Lo = Lo and then R.Len = Len);
            if Form = Regions_Code then
               Code_Body (Pool, R, Width, Image, Words, Texts, Store, Where, F);
            else
               Code_List_Body (Pool, R, Width, Image, Words, Texts, Store, Where, F);
            end if;
            if not R.Room then
               Result := No_Room;
               return;
            elsif R.Ok then
               Push (Store, Where, T_Code, Image, Row, Result);
               return;
            end if;
            for T in Kept'Range loop
               if Kept (T) in 0 .. Count (Where, T) then
                  Truncate (Where, T, Kept (T));
               end if;
            end loop;
            F.Texts := Kept_Texts;
            Image := Headed;
            R := (Lo => Lo, Len => Len, At_Pos => At_Head, Ok => True, Room => True);
         end loop;
      end if;
      Take (R, Left (R), Part);
      Set_Span_Field (Image, T_Code, Code_Slot (F_Image), Part);
      Result := Settle (R);
      if Result = Decoded then
         Push (Store, Where, T_Code, Image, Row, Result);
      end if;
   end Code_Section;

   Save_Words_Len      : constant := 8;
   Save_Guid_Len       : constant := 24;
   Save_Guid_Byte_Len  : constant := 25;
   Save_Guid_Words_Len : constant := 32;
   Save_Digest_Len     : constant := 48;

   function Tail_Of (Left_Bytes : Big; Has_Digest : Boolean) return Save_Tail is
     (if Left_Bytes = 0 then No_Tail
      elsif not Has_Digest then Other_Tail
      elsif Left_Bytes = Save_Words_Len then Words_Tail
      elsif Left_Bytes = Save_Guid_Len then Guid_Tail
      elsif Left_Bytes = Save_Guid_Byte_Len then Guid_Byte_Tail
      elsif Left_Bytes = Save_Guid_Words_Len then Guid_Words_Tail
      elsif Left_Bytes = Save_Digest_Len then Digest_Tail
      else Other_Tail);

   procedure Save_Section
     (Pool : Byte_Array; Lo, Len : Big; Section : U32; Words : in out Word_Array; Texts : in out Text_Array;
      Store : in out Byte_Array; Where : in out Region_Map; F : in out Fill; Row : out Big; Result : out Outcome)
   with
     Pre  => Pool'First = 0 and then Pool'Length <= U32_Last and then Fits (Pool'Length, Lo, Len)
       and then Fits_Out (Words, Texts, F),
     Post => Fits_Out (Words, Texts, F)
   is
      R      : Reader := (Lo => Lo, Len => Len, At_Pos => 0, Ok => True, Room => True);
      Image  : Row_Image := Blank_Of (T_Save_Record, Section, 0);
      Ps     : constant Place_Desc := Places (T_Save_Record);
      Digest : Boolean := False;
      Tail   : Save_Tail;
   begin
      Row := 0;
      Read (Lw.Declared_Layouts.Save_Record, T_Save_Record, Pool, R, Image, Words, Texts, Store, Where, F);
      if Save_Record_Slot (F_Digest96) < Ps.Count and then Fits (Max_Row, Ps.Items (Save_Record_Slot (F_Digest96)).Offset, Span_Size) then
         Digest := Get_Span (Image, Ps.Items (Save_Record_Slot (F_Digest96)).Offset).Len /= 0;
      end if;
      Tail := Tail_Of (Left (R), Digest);
      Set_Field (Image, T_Save_Record, Save_Record_Slot (F_Tail_Form), U32 (Save_Tail'Pos (Tail)));
      Read (Save_Tail_Layout (Tail), T_Save_Record, Pool, R, Image, Words, Texts, Store, Where, F);
      Result := Settle (R);
      if Result = Decoded and then R.At_Pos /= Len then
         Result := Faulted;
      end if;
      if Result = Decoded then
         Push (Store, Where, T_Save_Record, Image, Row, Result);
      end if;
   end Save_Section;

   type Route is
     (Unknown, Described, Bookmarks_Route, Scopes_Route, Paths_Route, Font_Route, Type_Ref_Route, Icon_Route,
      Image_Route, Picture_Route, Tag_Store_Route, Variant_Route, Metafile_Route, Code_Route, Save_Route, C_Heap_Route,
      Directory_Route);

   type Plan is record
      Way      : Route;
      Head     : Stored;
      L        : Layout;
      Form     : U32;
      Preset   : Natural;
      Bits     : U32;
   end record;

   No_Preset : constant := Natural'Last;

   function Plan_Of (Tag : U32) return Plan with
     Global => null
   is
   begin
      return
     (if Tag = Titl then (Described, T_Text_Block, Text_Pascal, Text_Form'Pos (Lw.Declared_Decode.Text_Pascal), Text_Block_Slot (F_Words), 0)
      elsif Tag = Strg or else Tag = Hlpt or else Tag = Hlpw then
        (Described, T_Text_Block, Text_Counted, Text_Form'Pos (Lw.Declared_Decode.Text_Counted), Text_Block_Slot (F_Words), 0)
      elsif Tag = Hlpp or else Tag = Dllp or else Tag = Menu_Path or else Tag = Rtmp then
        (Described, T_Text_Block, Text_Path, Text_Form'Pos (Lw.Declared_Decode.Text_Path), Text_Block_Slot (F_Words), 0)
      elsif Tag = Libn or else Tag = Cpst or else Tag = Cpsp then
        (Described, T_Text_Block, Text_List, Text_Form'Pos (Lw.Declared_Decode.Text_List), Text_Block_Slot (F_Words), 0)
      elsif Tag = Ccst then
        (Described, T_Text_Block, Text_Symbols, Text_Form'Pos (Lw.Declared_Decode.Text_Symbols), Text_Block_Slot (F_Words), 0)
      elsif Tag = Vins then
        (Described, T_Text_Block, Text_Slots, Text_Form'Pos (Lw.Declared_Decode.Text_Slots), Text_Block_Slot (F_Words), 0)
      elsif Tag = Hbuf then
        (Described, T_Text_Block, Lw.Declared_Layouts.Text_Counted_List,
         Text_Form'Pos (Lw.Declared_Decode.Text_Counted_List), Text_Block_Slot (F_Words), 0)
      elsif Tag = String_List then
        (Described, T_Text_Block, Lw.Declared_Layouts.Text_Short_List,
         Text_Form'Pos (Lw.Declared_Decode.Text_Short_List), Text_Block_Slot (F_Words), 0)
      elsif Tag = Bkmk then (Bookmarks_Route, T_Text_Block, Tail_Rest, 0, No_Preset, 0)
      elsif Tag = Lpth then (Paths_Route, T_Text_Block, Tail_Rest, 0, No_Preset, 0)
      elsif Tag = Muid or else Tag = Cnst or else Tag = Lpin or else Tag = Ipsr or else Tag = Fpse or else Tag = Bdse
        or else Tag = Dldr or else Tag = Vpdp or else Tag = Gtmi or else Tag = Hbin
      then (Described, T_Number_Block, Number_Words, Number_Form'Pos (Words_Form), Number_Block_Slot (F_Words), 0)
      elsif Tag = Cout then (Described, T_Number_Block, Number_Cout, Number_Form'Pos (Words_Form), Number_Block_Slot (F_Words), 0)
      elsif Tag = Nuid or else Tag = Suid or else Tag = Bnid or else Tag = Fpex or else Tag = Bdex then
        (Described, T_Number_Block, Number_Counted, Number_Form'Pos (Counted_Form), Number_Block_Slot (F_Words), 0)
      elsif Tag = Picc or else Tag = Fprt or else Tag = Vims then
        (Described, T_Number_Block, Number_Halves, Number_Form'Pos (Halves_Form), Number_Block_Slot (F_Words), 0)
      elsif Tag = Cpmp then
        (Described, T_Number_Block, Number_Little, Number_Form'Pos (Little_Counted_Form), Number_Block_Slot (F_Words), 0)
      elsif Tag = Gcdi then (Scopes_Route, T_Number_Block, Tail_Rest, 0, No_Preset, 0)
      elsif Tag = Bfal then
        (Described, T_Number_Block, Number_Records, Number_Form'Pos (Records_Form), Number_Block_Slot (F_Words), 0)
      elsif Tag = Gcpr then
        (Described, T_Number_Block, Number_Zeros, Number_Form'Pos (Zeros_Form), Number_Block_Slot (F_Words), 0)
      elsif Tag = Flag then
        (Described, T_Number_Block, Number_Bytes, Number_Form'Pos (Bytes_Form), Number_Block_Slot (F_Words), 0)
      elsif Tag = Hlpx or else Tag = Hlpu or else Tag = Palm then
        (Described, T_Number_Block, Number_Little_Words, Number_Form'Pos (Little_Words_Form), Number_Block_Slot (F_Words), 0)
      elsif Tag = Rtsg or else Tag = Obsg or else Tag = Ccsg or else Tag = Bdpw then
        (Described, T_Digest, Digest_Plain, Digest_Form'Pos (Plain), No_Preset, 0)
      elsif Tag = Scsr then (Described, T_Digest, Digest_Versioned, Digest_Form'Pos (Versioned), No_Preset, 0)
      elsif Tag = Vers then (Described, T_Version, Version_Record, 0, No_Preset, 0)
      elsif Tag = Lvsr then (Save_Route, T_Save_Record, Tail_Rest, 0, No_Preset, 0)
      elsif Tag = Hist then (Described, T_History, Lw.Declared_Layouts.History, 0, No_Preset, 0)
      elsif Tag = Ftab then (Font_Route, T_Font_Table, Tail_Rest, 0, No_Preset, 0)
      elsif Tag = Conp or else Tag = Cpc2 or else Tag = Cpd2 or else Tag = Fptd then
        (Type_Ref_Route, T_Type_Ref, Tail_Rest, 0, No_Preset, 0)
      elsif Tag = Icl8 then (Icon_Route, T_Icon, Icon_Image, 0, No_Preset, 8)
      elsif Tag = Icl4 then (Icon_Route, T_Icon, Icon_Image, 0, No_Preset, 4)
      elsif Tag = Lw.Declared_Tags.Icon then (Icon_Route, T_Icon, Icon_Image, 0, No_Preset, 1)
      elsif Tag = Dsim then (Image_Route, T_Image, Tail_Rest, 0, No_Preset, 0)
      elsif Tag = Mngi then (Picture_Route, T_Picture, Tail_Rest, 0, No_Preset, 0)
      elsif Tag = Vicd then (Code_Route, T_Code, Tail_Rest, 0, No_Preset, 0)
      elsif Tag = Vits or else Tag = Bdts or else Tag = Fpts then (Tag_Store_Route, T_Tag_Store, Tail_Rest, 0, No_Preset, 0)
      elsif Tag = Str then (Variant_Route, T_Variant, Tail_Rest, 0, No_Preset, 0)
      elsif Tag = Prt then (Described, T_Print, Print, 0, No_Preset, 0)
      elsif Tag = Wemf then (Metafile_Route, T_Metafile, Tail_Rest, 0, No_Preset, 0)
      elsif Tag = Trec then (Described, T_Text_Record, Text_Record, 0, No_Preset, 0)
      elsif Tag = Bdhc or else Tag = Fphc then (C_Heap_Route, T_C_Heap, Tail_Rest, 0, No_Preset, 0)
      elsif Tag = Adir then (Directory_Route, T_Directory, Tail_Rest, 0, No_Preset, 0)
      else (Unknown, T_Text_Block, Tail_Rest, 0, No_Preset, 0));
   end Plan_Of;

   procedure Mng_Section
     (Pool : Byte_Array; Lo, Len : Big; Section : U32; Words : in out Word_Array; Texts : in out Text_Array;
      Store : in out Byte_Array; Where : in out Region_Map; F : in out Fill; Row : out Big; Result : out Outcome)
   with
     Pre  => Pool'First = 0 and then Pool'Length <= U32_Last and then Fits (Pool'Length, Lo, Len)
       and then Fits_Out (Words, Texts, F),
     Post => Fits_Out (Words, Texts, F)
   is
      R     : Reader := (Lo => Lo, Len => Len, At_Pos => 0, Ok => True, Room => True);
      Image : Row_Image;
   begin
      Picture (Pool, R, Section, Words, Texts, Store, Where, F, Row, Result);
      if Result = Decoded and then Row in 0 .. Cap (Where, T_Picture) - 1 then
         Image := Load (Store, Where, T_Picture, Row);
         Set_Span_Field (Image, T_Picture, Picture_Slot (F_Rest),
                         (First => U32 (Lo + R.At_Pos), Len => U32 (Len - R.At_Pos)));
         Save (Store, Where, T_Picture, Row, Image);
      end if;
   end Mng_Section;

   procedure Decode
     (Tag : U32; Pool : Byte_Array; Lo, Len : Big; Section : U32; Version : Version_Context; Words : in out Word_Array;
      Texts : in out Text_Array; Store : in out Byte_Array; Where : in out Region_Map; F : in out Fill;
      Head : out Table_Id; Row : out Big; Result : out Outcome; Inline : out Boolean)
   is
      P     : constant Plan := Plan_Of (Tag);
      Image : Row_Image := Blank_Of (P.Head, Section, P.Form);
   begin
      Head := P.Head;
      Row := 0;
      Result := Unknown_Tag;
      Inline := False;
      case P.Way is
         when Unknown =>
            Head := T_Opaque;
         when Described =>
            if P.Head = T_Number_Block then
               Set_Rows (Image, P.Head, Number_Block_Slot (F_Records), Count (Where, T_Number_Record), 0);
            end if;
            if P.Preset /= No_Preset then
               Set_Rows (Image, P.Head, P.Preset, F.Words, 0);
            end if;
            Head_Of (P.L, P.Head, Pool, Lo, Len, Image, Words, Texts, Store, Where, F, Row, Result);
         when Icon_Route =>
            if Len /= Icon_Pixels * Big (P.Bits) / Byte_Bits then
               Result := Faulted;
            else
               Set_Field (Image, T_Icon, Icon_Slot (F_Bits), P.Bits);
               Head_Of (Icon_Image, T_Icon, Pool, Lo, Len, Image, Words, Texts, Store, Where, F, Row, Result);
            end if;
         when Bookmarks_Route =>
            Bookmarks (Pool, Lo, Len, Section, Words, Texts, Store, Where, F, Row, Result);
         when Paths_Route =>
            Paths (Pool, Lo, Len, Section, Words, Texts, Store, Where, F, Row, Result);
         when Scopes_Route =>
            Scopes (Pool, Lo, Len, Section, Words, Texts, Store, Where, F, Row, Result);
         when Font_Route =>
            Font_Table (Pool, Lo, Len, Section, Words, Texts, Store, Where, F, Row, Result);
         when Type_Ref_Route =>
            Type_Ref (Pool, Lo, Len, Section, Tag, Version, Store, Where, Row, Result, Inline);
         when Image_Route =>
            Image_Section (Pool, Lo, Len, Section, Words, Texts, Store, Where, F, Row, Result);
         when Picture_Route =>
            Mng_Section (Pool, Lo, Len, Section, Words, Texts, Store, Where, F, Row, Result);
         when Tag_Store_Route =>
            Tag_Store (Pool, Lo, Len, Section, Tag /= Vits, Version, Words, Texts, Store, Where, F, Row, Result);
         when Variant_Route =>
            if Len /= 0 and then Big (Pool (Lo)) = Len - 1 then
               Head := T_Text_Block;
               Image := Blank_Of (T_Text_Block, Section, Text_Form'Pos (Lw.Declared_Decode.Text_Pascal));
               Set_Rows (Image, T_Text_Block, Text_Block_Slot (F_Words), F.Words, 0);
               Head_Of (Text_Pascal, T_Text_Block, Pool, Lo, Len, Image, Words, Texts, Store, Where, F, Row, Result);
            else
               Result := (if Version.Known then Needs_Variant else Faulted);
            end if;
         when Metafile_Route =>
            Metafile (Pool, Lo, Len, Section, Words, Texts, Store, Where, F, Row, Result);
         when Code_Route =>
            Code_Section (Pool, Lo, Len, Section, Words, Texts, Store, Where, F, Row, Result);
         when Save_Route =>
            Save_Section (Pool, Lo, Len, Section, Words, Texts, Store, Where, F, Row, Result);
         when C_Heap_Route =>
            C_Heap (Pool, Lo, Len, Section, Words, Texts, Store, Where, F, Row, Result);
         when Directory_Route =>
            Directory (Pool, Lo, Len, Section, Words, Texts, Store, Where, F, Row, Result);
      end case;
   end Decode;

end Lw.Declared_Decode;
