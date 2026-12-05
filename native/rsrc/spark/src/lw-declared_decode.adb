with Lw.Imports;
with Lw.Declared_Layouts; use Lw.Declared_Layouts;
with Lw.Declared_Tags;    use Lw.Declared_Tags;

package body Lw.Declared_Decode is

   Picture_Png_Head : constant := 13;
   Picture_Mng_Head : constant := 28;
   Image_Header_Len : constant := 16;
   Image_Gap        : constant := 6;
   Image_Padded_Gap : constant := 8;
   Image_Png_At     : constant := 46;
   Image_Padded_At  : constant := 48;
   Signature_Len    : constant := 8;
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

   function Field_Of (Image : Row_Image; T : Table_Id; Slot : Natural) return U32 is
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
     (Store  : in out Bytes;
      Where  : in out Lw.Words;
      T      : Stored;
      Image  : Row_Image;
      Row    : out Big;
      Result : out Outcome)
   with
     Pre  => Laid_Out (Store'Length, Where),
     Post => Laid_Out (Store'Length, Where) and then Same_Regions (Where'Old, Where)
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
     (L      : Layout;
      T      : Stored;
      Pool   : Bytes;
      Lo     : Big;
      Len    : Big;
      Image  : in out Row_Image;
      Words  : in out Word_Table;
      Texts  : in out Text_Table;
      Store  : in out Bytes;
      Where  : in out Lw.Words;
      F      : in out Fill;
      Row    : out Big;
      Result : out Outcome)
   with
     Pre  => Pool'Length <= U32_Last and then Fits (Pool'Length, Lo, Len)
       and then Fits_Out (Words, Texts, Store, Where, F),
     Post => Fits_Out (Words, Texts, Store, Where, F) and then Same_Regions (Where'Old, Where)
   is
      R : Reader := (Lo => Lo, Len => Len, At_Pos => 0, Ok => True, Room => True);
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

   procedure Bookmarks
     (Pool    : Bytes;
      Lo      : Big;
      Len     : Big;
      Section : U32;
      Words   : in out Word_Table;
      Texts   : in out Text_Table;
      Store   : in out Bytes;
      Where   : in out Lw.Words;
      F       : in out Fill;
      Row     : out Big;
      Result  : out Outcome)
   with
     Pre  => Pool'Length <= U32_Last and then Fits (Pool'Length, Lo, Len)
       and then Fits_Out (Words, Texts, Store, Where, F),
     Post => Fits_Out (Words, Texts, Store, Where, F) and then Same_Regions (Where'Old, Where)
   is
      R       : Reader := (Lo => Lo, Len => Len, At_Pos => 0, Ok => True, Room => True);
      Image   : Row_Image := Blank_Of (T_Text_Block, Section, Form_Code (Text_Form'Pos (Text_Bookmarks)));
      Texts_0 : constant Big := F.Texts;
      Words_0 : constant Big := F.Words;
      First   : U32;
      Second  : U32;
      Elem    : Row_Image;
      Text    : Span;
   begin
      Row := 0;
      Get_Int (Pool, R, Be32, First);
      if R.Ok and then Big (First) > Len then
         R.Ok := False;
      end if;
      for Table in 1 .. 2 loop
         pragma Loop_Invariant (Valid (Pool, R) and then R.Lo = Lo and then R.Len = Len
                                and then Fits_Out (Words, Texts, Store, Where, F)
                                and then Same_Regions (Where'Loop_Entry, Where)
                                and then F.Texts >= Texts_0 and then F.Words >= Words_0);
         if Table = 2 then
            Get_Int (Pool, R, Be32, Second);
            if R.Ok and then Big (Second) > Len then
               R.Ok := False;
            end if;
         else
            Second := First;
         end if;
         exit when not R.Ok;
         for K in 1 .. Big (Second) loop
            pragma Loop_Invariant (Valid (Pool, R) and then R.Lo = Lo and then R.Len = Len
                                   and then Fits_Out (Words, Texts, Store, Where, F)
                                   and then Same_Regions (Where'Loop_Entry, Where)
                                   and then F.Texts >= Texts_0 and then F.Words >= Words_0);
            exit when not R.Ok;
            for W in 1 .. (if Table = 1 then 2 else 1) loop
               pragma Loop_Invariant (Valid (Pool, R) and then R.Lo = Lo and then R.Len = Len
                                      and then Fits_Out (Words, Texts, Store, Where, F)
                                      and then Same_Regions (Where'Loop_Entry, Where)
                                      and then F.Texts >= Texts_0 and then F.Words >= Words_0);
               Elem := Blank;
               Get_Int (Pool, R, Be32, Second);
               Set (Elem, Word_At (0), Second);
               if R.Ok then
                  Add (T_Word, Elem, Words, Texts, Store, Where, F, R);
               end if;
            end loop;
            Elem := Blank;
            Get_Int (Pool, R, Be32, Second);
            Take (R, Big (Second), Text);
            Set_Span (Elem, 0, Text);
            if R.Ok then
               Add (T_Text, Elem, Words, Texts, Store, Where, F, R);
            end if;
         end loop;
      end loop;
      Result := Settle (R);
      if Result /= Decoded then
         return;
      end if;
      Set_Field (Image, T_Text_Block, Block_Value_Slot, First);
      Set_Rows (Image, T_Text_Block, Block_Texts_Slot, Texts_0, F.Texts - Texts_0);
      Set_Rows (Image, T_Text_Block, Block_Words_Slot, Words_0, F.Words - Words_0);
      Text := (First => U32 (R.Lo + R.At_Pos), Len => U32 (Left (R)));
      Set_Span_Field (Image, T_Text_Block, Block_Rest_Slot, Text);
      Push (Store, Where, T_Text_Block, Image, Row, Result);
   end Bookmarks;

   procedure Font_Table
     (Pool    : Bytes;
      Lo      : Big;
      Len     : Big;
      Section : U32;
      Words   : in out Word_Table;
      Texts   : in out Text_Table;
      Store   : in out Bytes;
      Where   : in out Lw.Words;
      F       : in out Fill;
      Row     : out Big;
      Result  : out Outcome)
   with
     Pre  => Pool'Length <= U32_Last and then Fits (Pool'Length, Lo, Len)
       and then Fits_Out (Words, Texts, Store, Where, F),
     Post => Fits_Out (Words, Texts, Store, Where, F) and then Same_Regions (Where'Old, Where)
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
         pragma Loop_Invariant (Valid (Pool, R) and then R.Lo = Lo and then R.Len = Len
                                and then Laid_Out (Store'Length, Where) and then K < Count (Where, T_Font));
         exit when not R.Ok;
         Font := Load (Store, Where, T_Font, K);
         if Field_Of (Font, T_Font, Font_Offset_Slot) /= 0 then
            if Big (Field_Of (Font, T_Font, Font_Offset_Slot)) /= R.At_Pos then
               R.Ok := False;
            else
               Get_Int (Pool, R, Byte, Size);
               Take (R, Big (Size), Name);
               Set_Span_Field (Font, T_Font, Font_Name_Slot, Name);
               Save (Store, Where, T_Font, K, Font);
            end if;
         end if;
      end loop;
      Result := Settle (R);
      if Result /= Decoded then
         return;
      end if;
      Name := (First => U32 (R.Lo + R.At_Pos), Len => U32 (Left (R)));
      Set_Span_Field (Image, T_Font_Table, Font_Rest_Slot, Name);
      Push (Store, Where, T_Font_Table, Image, Row, Result);
   end Font_Table;

   procedure Picture
     (Pool    : Bytes;
      R       : in out Reader;
      Section : U32;
      Words   : in out Word_Table;
      Texts   : in out Text_Table;
      Store   : in out Bytes;
      Where   : in out Lw.Words;
      F       : in out Fill;
      Row     : out Big;
      Result  : out Outcome)
   with
     Pre  => Valid (Pool, R) and then Fits_Out (Words, Texts, Store, Where, F),
     Post => Valid (Pool, R) and then R.Lo = R'Old.Lo and then R.Len = R'Old.Len
       and then Fits_Out (Words, Texts, Store, Where, F) and then Same_Regions (Where'Old, Where)
   is
      Is_Png  : Boolean;
      Lead    : U32;
      Image   : Row_Image;
      Head_At : Big;
      Crc     : U32;
      Stated  : U32;
      Kind    : U32;
      Data    : Span;
      Elem    : Row_Image;
      Type_At : Big;
      First   : constant Big := Count (Where, T_Picture_Chunk);
      Ended   : Boolean := False;
   begin
      Row := 0;
      Is_Png := Left (R) >= Signature_Len
        and then (Pool (R.Lo + R.At_Pos) = 16#89# and then Pool (R.Lo + R.At_Pos + 1) = 16#50#
                  and then Pool (R.Lo + R.At_Pos + 2) = 16#4e# and then Pool (R.Lo + R.At_Pos + 3) = 16#47#
                  and then Pool (R.Lo + R.At_Pos + 4) = 16#0d# and then Pool (R.Lo + R.At_Pos + 5) = 16#0a#
                  and then Pool (R.Lo + R.At_Pos + 6) = 16#1a# and then Pool (R.Lo + R.At_Pos + 7) = 16#0a#);
      Image := Blank_Of (T_Picture, Section, Form_Code (if Is_Png then Picture_Form'Pos (Png) else Picture_Form'Pos (Mng)));
      Lead := (if Is_Png then Png_Lead else Mng_Lead);
      Expect (Pool, R, Lead, Be32);
      Expect (Pool, R, Signature_Tail, Be32);
      Expect (Pool, R, (if Is_Png then Picture_Png_Head else Picture_Mng_Head), Be32);
      Head_At := R.At_Pos;
      Expect (Pool, R, (if Is_Png then Ihdr else Mhdr), Be32);
      Read ((if Is_Png then Png_Head else Mng_Head), T_Picture, Pool, R, Image, Words, Texts, Store, Where, F);
      if R.Ok and then R.At_Pos >= Head_At then
         Lw.Imports.Crc32 (Pool, R.Lo + Head_At, R.At_Pos - Head_At, Crc);
         Expect (Pool, R, Crc, Be32);
      else
         R.Ok := False;
      end if;
      for K in 0 .. R.Len loop
         pragma Loop_Invariant (Valid (Pool, R) and then R.Lo = R'Loop_Entry.Lo and then R.Len = R'Loop_Entry.Len
                                and then Fits_Out (Words, Texts, Store, Where, F)
                                and then Same_Regions (Where'Loop_Entry, Where));
         exit when not R.Ok or else Ended;
         Get_Int (Pool, R, Be32, Stated);
         Type_At := R.At_Pos;
         Get_Int (Pool, R, Be32, Kind);
         Take (R, Big (Stated), Data);
         if R.Ok and then R.At_Pos >= Type_At then
            Lw.Imports.Crc32 (Pool, R.Lo + Type_At, R.At_Pos - Type_At, Crc);
            Expect (Pool, R, Crc, Be32);
         else
            R.Ok := False;
         end if;
         if R.Ok then
            Elem := Blank;
            Set_Field (Elem, T_Picture_Chunk, Chunk_Type_Slot, Kind);
            Set_Span_Field (Elem, T_Picture_Chunk, Chunk_Data_Slot, Data);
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
      Set_Rows (Image, T_Picture, Chunks_Slot, First, Count (Where, T_Picture_Chunk) - First);
      Push (Store, Where, T_Picture, Image, Row, Result);
   end Picture;

   procedure Image_Section
     (Pool    : Bytes;
      Lo      : Big;
      Len     : Big;
      Section : U32;
      Words   : in out Word_Table;
      Texts   : in out Text_Table;
      Store   : in out Bytes;
      Where   : in out Lw.Words;
      F       : in out Fill;
      Row     : out Big;
      Result  : out Outcome)
   with
     Pre  => Pool'Length <= U32_Last and then Fits (Pool'Length, Lo, Len)
       and then Fits_Out (Words, Texts, Store, Where, F),
     Post => Fits_Out (Words, Texts, Store, Where, F) and then Same_Regions (Where'Old, Where)
   is
      R      : Reader := (Lo => Lo, Len => Len, At_Pos => 0, Ok => True, Room => True);
      Image  : Row_Image := Blank_Of (T_Image, Section, Form_Code (Image_Form'Pos (Header_Form)));
      Gap    : Span;
      Pixels : Span;
      Pic    : Big;
      Size   : U64;
      Stated : U32;
      Png_Here, Png_Padded : Boolean;

      function Png_At (At_Offset : Big) return Boolean is
        (Len >= At_Offset + Signature_Len
         and then Pool (Lo + At_Offset) = 16#89# and then Pool (Lo + At_Offset + 1) = 16#50#
         and then Pool (Lo + At_Offset + 2) = 16#4e# and then Pool (Lo + At_Offset + 3) = 16#47#
         and then Pool (Lo + At_Offset + 4) = 16#0d# and then Pool (Lo + At_Offset + 5) = 16#0a#
         and then Pool (Lo + At_Offset + 6) = 16#1a# and then Pool (Lo + At_Offset + 7) = 16#0a#)
      with Pre => At_Offset in 0 .. Image_Padded_At;
   begin
      Row := 0;
      Set_Field (Image, T_Image, Image_Picture_Slot, None);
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
         Take (R, (if Png_Here then Image_Gap else Image_Padded_Gap), Gap);
         Set_Span_Field (Image, T_Image, Image_Gap_Slot, Gap);
         if R.Ok then
            Picture (Pool, R, Section, Words, Texts, Store, Where, F, Pic, Result);
            if Result /= Decoded then
               return;
            end if;
            Set_Field (Image, T_Image, Image_Picture_Slot, U32 (Pic));
         end if;
      else
         Set_Field (Image, T_Image, Form_Slot, Form_Code (Image_Form'Pos (Raster_Form)));
         Take (R, Image_Gap, Gap);
         Set_Span_Field (Image, T_Image, Image_Gap_Slot, Gap);
         Size := U64 (Field_Of (Image, T_Image, Image_Width_Slot)) * U64 (Field_Of (Image, T_Image, Image_Height_Slot))
           * U64 (Field_Of (Image, T_Image, Image_Depth_Slot)) / Byte_Bits;
         Stated := Field_Of (Image, T_Image, Image_Bytes_Slot);
         if Stated >= 2 ** 31 or else U64 (Stated) /= Size then
            R.Ok := False;
         else
            Take (R, Big (Stated), Pixels);
            Set_Span_Field (Image, T_Image, Image_Pixels_Slot, Pixels);
         end if;
      end if;
      Result := Settle (R);
      if Result /= Decoded then
         return;
      end if;
      Gap := (First => U32 (R.Lo + R.At_Pos), Len => U32 (Left (R)));
      Set_Span_Field (Image, T_Image, Image_Trailer_Slot, Gap);
      Push (Store, Where, T_Image, Image, Row, Result);
   end Image_Section;

   procedure Tag_Store
     (Pool    : Bytes;
      Lo      : Big;
      Len     : Big;
      Section : U32;
      Diagram : Boolean;
      Version : Version_Context;
      Words   : in out Word_Table;
      Texts   : in out Text_Table;
      Store   : in out Bytes;
      Where   : in out Lw.Words;
      F       : in out Fill;
      Row     : out Big;
      Result  : out Outcome)
   with
     Pre  => Pool'Length <= U32_Last and then Fits (Pool'Length, Lo, Len)
       and then Fits_Out (Words, Texts, Store, Where, F),
     Post => Fits_Out (Words, Texts, Store, Where, F) and then Same_Regions (Where'Old, Where)
   is
      R       : Reader := (Lo => Lo, Len => Len, At_Pos => 0, Ok => True, Room => True);
      Image   : Row_Image := Blank_Of (T_Tag_Store, Section,
                                       Form_Code (Tag_Store_Form'Pos (if Diagram then Diagram_Tags else Vi_Tags)));
      Frame   : Framing;
      V       : U32;
      N       : U32;
      Tags    : U32;
      Value   : U32;
      Elem    : Row_Image;
      Name    : Span;
      Body_S  : Span;
      Words_0 : constant Big := F.Words;
      First   : constant Big := Count (Where, T_Tag_Entry);
   begin
      Row := 0;
      if not Version.Known then
         Result := Faulted;
         return;
      end if;
      V := Version.Value and Version_Mask;
      Frame := (if V >= Version_15_0 then Length_Framed elsif V >= Version_8_0 then Bare else Self_Length);
      if Frame = Bare then
         Result := Faulted;
         return;
      end if;
      Set_Field (Image, T_Tag_Store, Tag_Framing_Slot, Form_Code (Framing'Pos (Frame)));
      Get_Int (Pool, R, Be32, N);
      if R.Ok and then Big (N) > Len then
         R.Ok := False;
      end if;
      for K in 1 .. (if R.Ok then Big (N) else 0) loop
         pragma Loop_Invariant (Valid (Pool, R) and then R.Lo = Lo and then R.Len = Len
                                and then Fits_Out (Words, Texts, Store, Where, F)
                                and then Same_Regions (Where'Loop_Entry, Where) and then F.Words >= Words_0);
         exit when not R.Ok;
         Tags := 1;
         if Diagram then
            Elem := Blank;
            Get_Int (Pool, R, Be32, Value);
            Set (Elem, Word_At (0), Value);
            if R.Ok then
               Add (T_Word, Elem, Words, Texts, Store, Where, F, R);
            end if;
            Get_Int (Pool, R, Be32, Tags);
            if R.Ok and then Big (Tags) > Len then
               R.Ok := False;
            end if;
            Elem := Blank;
            Set (Elem, Word_At (0), Tags);
            if R.Ok then
               Add (T_Word, Elem, Words, Texts, Store, Where, F, R);
            end if;
         end if;
         for J in 1 .. (if R.Ok then Big (Tags) else 0) loop
            pragma Loop_Invariant (Valid (Pool, R) and then R.Lo = Lo and then R.Len = Len
                                   and then Fits_Out (Words, Texts, Store, Where, F)
                                   and then Same_Regions (Where'Loop_Entry, Where) and then F.Words >= Words_0);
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
               Set_Span_Field (Elem, T_Tag_Entry, Entry_Name_Slot, Name);
               Set_Span_Field (Elem, T_Tag_Entry, Entry_Value_Slot, Body_S);
               Add (T_Tag_Entry, Elem, Words, Texts, Store, Where, F, R);
            end if;
         end loop;
      end loop;
      Result := Settle (R);
      if Result /= Decoded then
         return;
      end if;
      Set_Rows (Image, T_Tag_Store, Tag_Objects_Slot, Words_0, F.Words - Words_0);
      Set_Rows (Image, T_Tag_Store, Tag_Entries_Slot, First, Count (Where, T_Tag_Entry) - First);
      Name := (First => U32 (R.Lo + R.At_Pos), Len => U32 (Left (R)));
      Set_Span_Field (Image, T_Tag_Store, Tag_Rest_Slot, Name);
      Push (Store, Where, T_Tag_Store, Image, Row, Result);
   end Tag_Store;

   procedure Metafile
     (Pool    : Bytes;
      Lo      : Big;
      Len     : Big;
      Section : U32;
      Words   : in out Word_Table;
      Texts   : in out Text_Table;
      Store   : in out Bytes;
      Where   : in out Lw.Words;
      F       : in out Fill;
      Row     : out Big;
      Result  : out Outcome)
   with
     Pre  => Pool'Length <= U32_Last and then Fits (Pool'Length, Lo, Len)
       and then Fits_Out (Words, Texts, Store, Where, F),
     Post => Fits_Out (Words, Texts, Store, Where, F) and then Same_Regions (Where'Old, Where)
   is
      R      : Reader := (Lo => Lo, Len => Len, At_Pos => 0, Ok => True, Room => True);
      Image  : Row_Image := Blank_Of (T_Metafile, Section, 0);
      Size   : U32;
      Kind   : U32;
      Part   : Span;
      Elem   : Row_Image;
      First  : constant Big := Count (Where, T_Metafile_Record);
      Ended  : Boolean := False;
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
         Set_Span_Field (Image, T_Metafile, Header_Rest_Slot, Part);
      end if;
      for K in 0 .. Len loop
         pragma Loop_Invariant (Valid (Pool, R) and then R.Lo = Lo and then R.Len = Len
                                and then Fits_Out (Words, Texts, Store, Where, F)
                                and then Same_Regions (Where'Loop_Entry, Where));
         exit when not R.Ok or else Ended;
         Get_Int (Pool, R, Le32, Kind);
         Get_Int (Pool, R, Le32, Size);
         if R.Ok and then (Size < Emf_Record_Head or else Size mod Emf_Alignment /= 0) then
            R.Ok := False;
         end if;
         Take (R, Big (Size) - Emf_Record_Head, Part);
         if R.Ok then
            Elem := Blank;
            Set_Field (Elem, T_Metafile_Record, Record_Type_Slot, Kind);
            Set_Span_Field (Elem, T_Metafile_Record, Record_Data_Slot, Part);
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
      Set_Span_Field (Image, T_Metafile, Metafile_Rest_Slot, Part);
      Set_Rows (Image, T_Metafile, Records_Slot, First, Count (Where, T_Metafile_Record) - First);
      Push (Store, Where, T_Metafile, Image, Row, Result);
   end Metafile;

   procedure Type_Ref
     (Pool    : Bytes;
      Lo      : Big;
      Len     : Big;
      Section : U32;
      Tag     : U32;
      Version : Version_Context;
      Store   : in out Bytes;
      Where   : in out Lw.Words;
      Row     : out Big;
      Result  : out Outcome;
      Inline  : out Boolean)
   with
     Pre  => Pool'Length <= U32_Last and then Fits (Pool'Length, Lo, Len) and then Laid_Out (Store'Length, Where),
     Post => Laid_Out (Store'Length, Where) and then Same_Regions (Where'Old, Where)
   is
      Image : Row_Image := Blank_Of (T_Type_Ref, Section, Form_Code (Type_Ref_Form'Pos (Index_Form)));
      Rest  : Span;
   begin
      Row := 0;
      Inline := False;
      Set_Field (Image, T_Type_Ref, Ref_Pool_Slot, None);
      if Len = Half then
         Set_Field (Image, T_Type_Ref, Ref_Index_Slot, U32 (Pool (Lo)) * U8_Modulus + U32 (Pool (Lo + 1)));
         Push (Store, Where, T_Type_Ref, Image, Row, Result);
      elsif Len >= Half and then Big (Pool (Lo)) * U8_Modulus + Big (Pool (Lo + 1)) = Len then
         Set_Field (Image, T_Type_Ref, Form_Slot, Form_Code (Type_Ref_Form'Pos (Prefixed_Form)));
         Rest := (First => U32 (Lo + Half), Len => U32 (Len - Half));
         Set_Span_Field (Image, T_Type_Ref, Ref_Rest_Slot, Rest);
         Push (Store, Where, T_Type_Ref, Image, Row, Result);
      elsif Tag = Cpd2 or else not Version.Known then
         Result := Faulted;
      else
         Inline := (Version.Value and Version_Mask) < Version_8_6;
         Result := Needs_Pool;
      end if;
   end Type_Ref;

   procedure Decode
     (Tag     : U32;
      Pool    : Bytes;
      Lo      : Big;
      Len     : Big;
      Section : U32;
      Version : Version_Context;
      Words   : in out Word_Table;
      Texts   : in out Text_Table;
      Store   : in out Bytes;
      Where   : in out Lw.Words;
      F       : in out Fill;
      Head    : out Table_Id;
      Row     : out Big;
      Result  : out Outcome;
      Inline  : out Boolean)
   is
      Image : Row_Image;

      procedure Text_Block (Form : Text_Form; L : Layout) with
        Pre  => Fits_Out (Words, Texts, Store, Where, F),
        Post => Fits_Out (Words, Texts, Store, Where, F) and then Same_Regions (Where'Old, Where)
      is
      begin
         Head := T_Text_Block;
         Image := Blank_Of (T_Text_Block, Section, Form_Code (Text_Form'Pos (Form)));
         Set_Rows (Image, T_Text_Block, Block_Words_Slot, F.Words, 0);
         Head_Of (L, T_Text_Block, Pool, Lo, Len, Image, Words, Texts, Store, Where, F, Row, Result);
      end Text_Block;

      procedure Number_Block (Form : Number_Form; L : Layout) with
        Pre  => Fits_Out (Words, Texts, Store, Where, F),
        Post => Fits_Out (Words, Texts, Store, Where, F) and then Same_Regions (Where'Old, Where)
      is
      begin
         Head := T_Number_Block;
         Image := Blank_Of (T_Number_Block, Section, Form_Code (Number_Form'Pos (Form)));
         Set_Rows (Image, T_Number_Block, Number_Words_Slot, F.Words, 0);
         Head_Of (L, T_Number_Block, Pool, Lo, Len, Image, Words, Texts, Store, Where, F, Row, Result);
      end Number_Block;

      procedure Plain (T : Stored; Form : U32; L : Layout) with
        Pre  => Fits_Out (Words, Texts, Store, Where, F),
        Post => Fits_Out (Words, Texts, Store, Where, F) and then Same_Regions (Where'Old, Where)
      is
      begin
         Head := T;
         Image := Blank_Of (T, Section, Form);
         Head_Of (L, T, Pool, Lo, Len, Image, Words, Texts, Store, Where, F, Row, Result);
      end Plain;

      Bits : U32;
      R    : Reader;
   begin
      Head := T_Opaque;
      Row := 0;
      Result := Unknown_Tag;
      Inline := False;
      if Tag = Titl then
         Text_Block (Text_Pascal, Lw.Declared_Layouts.Text_Pascal);
      elsif Tag = Strg or else Tag = Hlpt then
         Text_Block (Text_Counted, Lw.Declared_Layouts.Text_Counted);
      elsif Tag = Hlpp or else Tag = Dllp then
         Text_Block (Text_Path, Lw.Declared_Layouts.Text_Path);
      elsif Tag = Libn or else Tag = Cpst or else Tag = Cpsp then
         Text_Block (Text_List, Lw.Declared_Layouts.Text_List);
      elsif Tag = Ccst then
         Text_Block (Text_Symbols, Lw.Declared_Layouts.Text_Symbols);
      elsif Tag = Vins then
         Text_Block (Text_Slots, Lw.Declared_Layouts.Text_Slots);
      elsif Tag = Bkmk then
         Head := T_Text_Block;
         Bookmarks (Pool, Lo, Len, Section, Words, Texts, Store, Where, F, Row, Result);
      elsif Tag = Muid or else Tag = Cnst or else Tag = Lpin or else Tag = Ipsr or else Tag = Fpse or else Tag = Bdse
        or else Tag = Dldr or else Tag = Vpdp
      then
         Number_Block (Words_Form, Number_Words);
      elsif Tag = Cout then
         Number_Block (Words_Form, Number_Cout);
      elsif Tag = Nuid or else Tag = Suid or else Tag = Bnid or else Tag = Fpex or else Tag = Bdex then
         Number_Block (Counted_Form, Number_Counted);
      elsif Tag = Picc then
         Number_Block (Halves_Form, Number_Halves);
      elsif Tag = Cpmp then
         Number_Block (Little_Counted_Form, Number_Little);
      elsif Tag = Gcdi or else Tag = Bfal then
         Number_Block (Count_Form, Number_Count);
      elsif Tag = Rtsg or else Tag = Obsg or else Tag = Ccsg or else Tag = Bdpw then
         Plain (T_Digest, Form_Code (Digest_Form'Pos (Plain)), Digest_Plain);
      elsif Tag = Scsr then
         Plain (T_Digest, Form_Code (Digest_Form'Pos (Versioned)), Digest_Versioned);
      elsif Tag = Vers then
         Plain (T_Version, 0, Version_Record);
      elsif Tag = Lvsr then
         Plain (T_Save_Record, 0, Lw.Declared_Layouts.Save_Record);
      elsif Tag = Hist then
         Plain (T_History, 0, Lw.Declared_Layouts.History);
      elsif Tag = Ftab then
         Head := T_Font_Table;
         Font_Table (Pool, Lo, Len, Section, Words, Texts, Store, Where, F, Row, Result);
      elsif Tag = Conp or else Tag = Cpc2 or else Tag = Cpd2 or else Tag = Fptd then
         Head := T_Type_Ref;
         Type_Ref (Pool, Lo, Len, Section, Tag, Version, Store, Where, Row, Result, Inline);
      elsif Tag = Icl8 or else Tag = Icl4 or else Tag = Lw.Declared_Tags.Icon then
         Head := T_Icon;
         Bits := (if Tag = Icl8 then 8 elsif Tag = Icl4 then 4 else 1);
         if Len /= Icon_Pixels * Big (Bits) / Byte_Bits then
            Result := Faulted;
         else
            Image := Blank_Of (T_Icon, Section, 0);
            Set_Field (Image, T_Icon, Icon_Bits_Slot, Bits);
            Head_Of (Icon_Image, T_Icon, Pool, Lo, Len, Image, Words, Texts, Store, Where, F, Row, Result);
         end if;
      elsif Tag = Dsim then
         Head := T_Image;
         Image_Section (Pool, Lo, Len, Section, Words, Texts, Store, Where, F, Row, Result);
      elsif Tag = Mngi then
         Head := T_Picture;
         R := (Lo => Lo, Len => Len, At_Pos => 0, Ok => True, Room => True);
         Picture (Pool, R, Section, Words, Texts, Store, Where, F, Row, Result);
         if Result = Decoded and then Row in 0 .. Cap (Where, T_Picture) - 1 then
            Image := Load (Store, Where, T_Picture, Row);
            Set_Span_Field (Image, T_Picture, Picture_Rest_Slot,
                            (First => U32 (Lo + R.At_Pos), Len => U32 (Len - R.At_Pos)));
            Save (Store, Where, T_Picture, Row, Image);
         end if;
      elsif Tag = Vicd then
         Plain (T_Code, 0, Code_Head);
      elsif Tag = Vits or else Tag = Bdts then
         Head := T_Tag_Store;
         Tag_Store (Pool, Lo, Len, Section, Tag = Bdts, Version, Words, Texts, Store, Where, F, Row, Result);
      elsif Tag = Prt then
         Plain (T_Print, 0, Print);
      elsif Tag = Wemf then
         Head := T_Metafile;
         Metafile (Pool, Lo, Len, Section, Words, Texts, Store, Where, F, Row, Result);
      elsif Tag = Trec then
         Plain (T_Text_Record, 0, Text_Record);
      end if;
   end Decode;

end Lw.Declared_Decode;
