with Ada.Characters.Handling;
with Ada.Containers.Vectors;
with Interfaces.C;  use Interfaces.C;
with System;        use System;
with Lw;            use Lw;
with Lw.Rows;       use Lw.Rows;
with Lw.Table_Rows; use Lw.Table_Rows;
with Lw.Encodings;
with Lw.Heap_Format;
with Lw.Utf8;
with Lw.Code_Pages;
with Lw.Text_Calls;

package body Text_Laws is

   Code_Page_Words : Lw.Code_Pages.Page_Table;

   package Sections is new Rows_Of (Section_Row, T_Section);
   package Coverages is new Rows_Of (Coverage_Row, T_Coverage);
   package Utf8_Rows is new Rows_Of (Utf8_Text_Row, T_Utf8_Text);
   package Summaries is new Rows_Of (Summary_Row, T_Summary);
   package Stored_Texts is new Rows_Of (Text_Row, T_Text);
   package Type_Rows is new Rows_Of (Type_Row, T_Type);
   package Blocks is new Rows_Of (Text_Block_Row, T_Text_Block);
   package Link_Lists is new Rows_Of (Link_List_Row, T_Link_List);
   package Fonts is new Rows_Of (Font_Row, T_Font);
   package Versions is new Rows_Of (Version_Row, T_Version);
   package Objects is new Rows_Of (Object_Row, T_Object);
   package Heaps is new Rows_Of (Heap_Row, T_Heap);
   package Records is new Rows_Of (Record_Row, T_Record);
   package Attributes is new Rows_Of (Attribute_Row, T_Attribute);

   Text_Field : constant := 14;
   Word_Bytes : constant := 4;

   function Last (N : U32) return Row_Index'Base is (Row_Index'Base (N) - 1);

   function Lw_Pool (D : Doc; Len : access size_t) return System.Address with
     Import, Convention => C, External_Name => "lw_pool";

   type Pool_Process is access procedure (C : in out Context; Pool : Byte_Array);

   procedure With_Pool (C : in out Context; Process : Pool_Process) is
      Len : aliased size_t := 0;
      At_Pool : constant System.Address := Lw_Pool (C.Document, Len'Access);
   begin
      if At_Pool = Null_Address or else Len = 0 then
         declare
            Empty : constant Byte_Array (0 .. -1) := [];
         begin
            Process (C, Empty);
         end;
         return;
      end if;
      declare
         Pool : constant Byte_Array (0 .. Index (Len) - 1) with Import, Address => At_Pool;
      begin
         Process (C, Pool);
      end;
   end With_Pool;

   function Within (Pool : Byte_Array; S : Span) return Span is
     (if Fits (Pool'Length, Big (S.First), Big (S.Len)) then S else Empty);

   function Encoding_Name (E : Lw.Encodings.Encoding) return String is
     (Ada.Characters.Handling.To_Lower (Lw.Encodings.Encoding'Image (E)));

   procedure Coverage_Per_Section (C : in out Context) is
      Nv, Ns : U32;
      V      : constant Coverages.Row_Access := Coverages.Get (C, Nv);
      S      : constant Sections.Row_Access := Sections.Get (C, Ns);
      pragma Unreferenced (S);
   begin
      if Nv /= Ns then
         Fail (C, T_Coverage, None, Img (U64 (Nv)) & " rows for " & Img (U64 (Ns)) & " sections");
      end if;
      for I in 0 .. Last (Nv) loop
         if V (I).Section /= U32 (I) then
            Fail (C, T_Coverage, U32 (I), "names section " & Img (U64 (V (I).Section)));
         end if;
         if V (I).Undecoded > V (I).Bytes then
            Fail (C, T_Coverage, U32 (I), Img (U64 (V (I).Undecoded)) & " undecoded of " & Img (U64 (V (I).Bytes))
                  & " bytes");
         end if;
      end loop;
   end Coverage_Per_Section;

   procedure Undecoded_By_Tag (C : in out Context) is
      Nv, Ns : U32;
      S      : constant Sections.Row_Access := Sections.Get (C, Ns);
      V      : constant Coverages.Row_Access := Coverages.Get (C, Nv);
   begin
      for I in 0 .. Last (Nv) loop
         if V (I).Undecoded /= 0 and then V (I).Section < Ns then
            Tally (C, U64 (S (Row_Index (V (I).Section)).Tag), U64 (V (I).Undecoded));
         end if;
      end loop;
   end Undecoded_By_Tag;

   Of_Rows    : constant := 16;
   Of_Classed : constant := 18;

   function Is_Type (F : Field_Info; T : Natural) return Boolean is (Natural (F.Kind) = T);

   function Refers_Table (F : Field_Info) return Boolean is (Natural (F.Refers) <= Table_Id'Pos (Table_Id'Last));

   Depth_Limit : constant := Table_Id'Pos (Table_Id'Last) + 1;

   Classed_Reach : array (Table_Id) of Boolean := [others => False];
   Classed_Kind  : array (Attribute_Space .. Opcode_Space, U16) of Boolean := [others => [others => False]];
   Classed_Ready : Boolean := False;

   procedure Ready_Classed (C : Context) is
      Changed : Boolean := True;
      Na      : U32;
      A       : constant Attributes.Row_Access := Attributes.Get (C, Na);
   begin
      while Changed loop
         Changed := False;
         for T in Table_Id loop
            declare
               Info : constant Info_Access := Describe (T);
            begin
               for I in 0 .. Natural (Info.Field_Count) - 1 loop
                  if not Classed_Reach (T)
                    and then (Is_Type (Info.Fields (I), Of_Classed)
                              or else (Is_Type (Info.Fields (I), Of_Rows) and then Refers_Table (Info.Fields (I))
                                       and then Classed_Reach (Table_Id'Val (Info.Fields (I).Refers))))
                  then
                     Classed_Reach (T) := True;
                     Changed := True;
                  end if;
               end loop;
            end;
         end loop;
      end loop;
      for I in 0 .. Last (Na) loop
         if A (I).Space <= Id_Space'Pos (Opcode_Space)
           and then A (I).Value in Value_Kind'Pos (Value_Unknown) | Value_Kind'Pos (Value_Number)
         then
            Classed_Kind (Id_Space'Val (A (I).Space), A (I).Id) := True;
         end if;
      end loop;
      Classed_Ready := True;
   end Ready_Classed;

   function Stored_Classed (D : Doc; T : Table_Id; Row : U64; Depth : Natural) return U64 is
      N   : U32;
      Raw : Byte_View_Access;
      Sum : U64 := 0;
   begin
      if not Classed_Reach (T) or else T = T_File or else Depth > Depth_Limit then
         return 0;
      end if;
      Raw := Raw_Rows (D, T, N);
      if Row >= U64 (N) then
         return 0;
      end if;
      declare
         Info   : constant Info_Access := Describe (T);
         At_Row : constant U64 := Row * U64 (Info.Row_Size);
      begin
         for I in 0 .. Natural (Info.Field_Count) - 1 loop
            declare
               F  : constant Field_Info := Info.Fields (I);
               At_Field : constant U64 := At_Row + U64 (F.Offset);
            begin
               if Is_Type (F, Of_Classed) then
                  Sum := Sum + Field_Value (Raw, At_Field + Word_Bytes, Word_Bytes);
               elsif Is_Type (F, Of_Rows) and then Refers_Table (F) then
                  for K in 1 .. Field_Value (Raw, At_Field + Word_Bytes, Word_Bytes) loop
                     Sum := Sum + Stored_Classed
                       (D, Table_Id'Val (F.Refers), Field_Value (Raw, At_Field, Word_Bytes) + K - 1, Depth + 1);
                  end loop;
               end if;
            end;
         end loop;
      end;
      return Sum;
   end Stored_Classed;

   function Record_Classed (C : Context; Heap : U32) return U64 is
      use Lw.Heap_Format;
      Nh, Nr : U32;
      H      : constant Heaps.Row_Access := Heaps.Get (C, Nh);
      R      : constant Records.Row_Access := Records.Get (C, Nr);
      Sum    : U64 := 0;
   begin
      if Heap >= Nh then
         return 0;
      end if;
      for K in U64 (H (Row_Index (Heap)).Records_First) + 1
        .. U64'Min (U64 (H (Row_Index (Heap)).Records_First) + U64 (H (Row_Index (Heap)).Records_Count), U64 (Nr))
      loop
         declare
            Rec : constant Record_Row := R (Row_Index (K - 1));
         begin
            if Rec.Shape = Code (Counted)
              and then Classed_Kind ((if Has (Rec.Form, Opcode) then Opcode_Space else Attribute_Space), Rec.Id)
            then
               Sum := Sum + U64 (Rec.Extent);
            end if;
         end;
      end loop;
      return Sum;
   end Record_Classed;

   function Open (D : Doc; Section : unsigned; Inner : access Doc) return Status with
     Import, Convention => C, External_Name => "lw_open";

   function Inner_Classed (C : Context; Section : U32) return U64;

   function Section_Classed (C : Context; S : Section_Row; Section : U32; V : Coverage_Row) return U64 is
      Found : U64 := 0;
   begin
      if S.Body_Table = Code (T_File) then
         Found := Inner_Classed (C, Section);
      elsif Natural (S.Body_Table) <= Table_Id'Pos (Table_Id'Last) then
         Found := Stored_Classed (C.Document, Table_Id'Val (S.Body_Table), U64 (S.Head), 0)
           + (if S.Body_Table = Code (T_Heap) then Record_Classed (C, S.Head) else 0);
      end if;
      return U64'Min (Found, U64 (V.Bytes) - U64 (V.Undecoded));
   end Section_Classed;

   function Inner_Classed (C : Context; Section : U32) return U64 is
      Inner : aliased Doc := No_Doc;
   begin
      if Open (C.Document, unsigned (Section), Inner'Access) /= Ok then
         return 0;
      end if;
      declare
         Ic     : constant Context := (C with delta Document => Inner);
         Ns, Nv : U32;
         S      : constant Sections.Row_Access := Sections.Get (Ic, Ns);
         V      : constant Coverages.Row_Access := Coverages.Get (Ic, Nv);
         Sum    : U64 := 0;
      begin
         for I in 0 .. Last (Nv) loop
            if V (I).Section < Ns then
               Sum := Sum + Section_Classed (Ic, S (Row_Index (V (I).Section)), V (I).Section, V (I));
            end if;
         end loop;
         return Sum;
      end;
   end Inner_Classed;

   procedure Classed_By_Tag (C : in out Context) is
      Nv, Ns  : U32;
      S       : constant Sections.Row_Access := Sections.Get (C, Ns);
      V       : constant Coverages.Row_Access := Coverages.Get (C, Nv);
      Classed : U64;
   begin
      if not Classed_Ready then
         Ready_Classed (C);
      end if;
      for I in 0 .. Last (Nv) loop
         if V (I).Section < Ns then
            Classed := Section_Classed (C, S (Row_Index (V (I).Section)), V (I).Section, V (I));
            if Classed /= 0 then
               Tally (C, U64 (S (Row_Index (V (I).Section)).Tag), Classed);
            end if;
         end if;
      end loop;
   end Classed_By_Tag;

   procedure Bytes_By_Tag (C : in out Context) is
      Nv, Ns : U32;
      S      : constant Sections.Row_Access := Sections.Get (C, Ns);
      V      : constant Coverages.Row_Access := Coverages.Get (C, Nv);
   begin
      for I in 0 .. Last (Nv) loop
         if V (I).Section < Ns then
            Tally (C, U64 (S (Row_Index (V (I).Section)).Tag), U64 (V (I).Bytes));
         end if;
      end loop;
   end Bytes_By_Tag;

   procedure Contested_In (C : in out Context; Pool : Byte_Array) is
      Ns, N : U32;
      Sum   : constant Summaries.Row_Access := Summaries.Get (C, Ns);
      V     : Lw.Encodings.Votes := Lw.Encodings.No_Votes;
   begin
      if Ns = 0 or else Sum (0).Text_Encoding_Basis /= Lw.Encodings.Basis'Pos (Lw.Encodings.Detected) then
         return;
      end if;
      declare
         S : constant Sections.Row_Access := Sections.Get (C, N);
      begin
         for K in 0 .. Last (N) loop
            Lw.Encodings.Add (V, Pool, S (K).Name);
         end loop;
      end;
      declare
         T : constant Stored_Texts.Row_Access := Stored_Texts.Get (C, N);
      begin
         for K in 0 .. Last (N) loop
            Lw.Encodings.Add (V, Pool, T (K).Content);
         end loop;
      end;
      declare
         T : constant Type_Rows.Row_Access := Type_Rows.Get (C, N);
      begin
         for K in 0 .. Last (N) loop
            Lw.Encodings.Add (V, Pool, T (K).Label);
         end loop;
      end;
      declare
         B : constant Blocks.Row_Access := Blocks.Get (C, N);
      begin
         for K in 0 .. Last (N) loop
            Lw.Encodings.Add (V, Pool, B (K).Text);
         end loop;
      end;
      declare
         L : constant Link_Lists.Row_Access := Link_Lists.Get (C, N);
      begin
         for K in 0 .. Last (N) loop
            Lw.Encodings.Add (V, Pool, L (K).Library);
         end loop;
      end;
      declare
         F : constant Fonts.Row_Access := Fonts.Get (C, N);
      begin
         for K in 0 .. Last (N) loop
            Lw.Encodings.Add (V, Pool, F (K).Name);
         end loop;
      end;
      declare
         R : constant Versions.Row_Access := Versions.Get (C, N);
      begin
         for K in 0 .. Last (N) loop
            Lw.Encodings.Add (V, Pool, R (K).Version_Text);
            Lw.Encodings.Add (V, Pool, R (K).Info_Text);
         end loop;
      end;
      declare
         O : constant Objects.Row_Access := Objects.Get (C, N);
      begin
         for K in 0 .. Last (N) loop
            Lw.Encodings.Add (V, Pool, O (K).Label);
         end loop;
      end;
      if Lw.Encodings.Contested (V) then
         Fail_Census
           (C, "two code pages read the most texts with telling pairs; "
            & Encoding_Name (Lw.Encodings.Encoding'Val (Sum (0).Text_Encoding)) & " chosen");
      end if;
   end Contested_In;

   procedure Encoding_Uncontested (C : in out Context) is
   begin
      With_Pool (C, Contested_In'Access);
   end Encoding_Uncontested;

   function Less (A : Span; B : Span) return Boolean is (if A.First /= B.First then A.First < B.First else A.Len < B.Len);

   package Span_Vectors is new Ada.Containers.Vectors (Positive, Span);
   package Span_Sorting is new Span_Vectors.Generic_Sorting (Less);

   procedure One_Per_Span_In (C : in out Context; Pool : Byte_Array) is
      Spans : Span_Vectors.Vector;
      Nt    : U32;
      Table : constant Utf8_Rows.Row_Access := Utf8_Rows.Get (C, Nt);
      R     : U64 := 0;
      I     : Natural := 0;
   begin
      for T in Table_Id loop
         if T /= T_Utf8_Text and then Layer_Of (T) /= Catalogue then
            declare
               Info : constant Info_Access := Describe (T);
               N    : U32 := 0;
               Raw  : Byte_View_Access := null;
            begin
               for F in 0 .. Natural (Info.Field_Count) - 1 loop
                  if Natural (Info.Fields (F).Kind) = Text_Field then
                     if Raw = null then
                        Raw := Raw_Rows (C.Document, T, N);
                     end if;
                     for K in 1 .. U64 (N) loop
                        declare
                           Base : constant U64 := (K - 1) * U64 (Info.Row_Size) + U64 (Info.Fields (F).Offset);
                           S    : constant Span :=
                             (First => U32 (Field_Value (Raw, Base, Word_Bytes)),
                              Len   => U32 (Field_Value (Raw, Base + Word_Bytes, Word_Bytes)));
                           In_Pool : constant Span := Within (Pool, S);
                        begin
                           if Lw.Utf8.Has_High (Pool, In_Pool) then
                              Spans.Append (S);
                           end if;
                        end;
                     end loop;
                  end if;
               end loop;
            end;
         end if;
      end loop;
      Span_Sorting.Sort (Spans);
      while I < Natural (Spans.Length) or else R < U64 (Nt) loop
         if I < Natural (Spans.Length) and then I > 0 and then Spans (I + 1) = Spans (I) then
            I := I + 1;
         else
            if R > 0 and then R < U64 (Nt)
              and then not Less (Table (Row_Index (R - 1)).Source, Table (Row_Index (R)).Source)
            then
               Fail (C, T_Utf8_Text, U32 (R), "the row does not follow the row before it");
            end if;
            if I = Natural (Spans.Length) or else (R < U64 (Nt) and then Less (Table (Row_Index (R)).Source, Spans (I + 1)))
            then
               declare
                  Source : constant Span := Table (Row_Index (R)).Source;
               begin
                  Fail (C, T_Utf8_Text, U32 (R), "the source " & Img (U64 (Source.First)) & "+" & Img (U64 (Source.Len)) & " "
                        & (if Lw.Utf8.Has_High (Pool, Within (Pool, Source)) then "is no text span"
                           else "holds no byte of 0x80 or more"));
               end;
               R := R + 1;
            elsif R = U64 (Nt) or else Less (Spans (I + 1), Table (Row_Index (R)).Source) then
               Fail (C, T_Utf8_Text, None, "the text span " & Img (U64 (Spans (I + 1).First)) & "+"
                     & Img (U64 (Spans (I + 1).Len)) & " has no row");
               I := I + 1;
            else
               R := R + 1;
               I := I + 1;
            end if;
         end if;
      end loop;
   end One_Per_Span_In;

   procedure Utf8_Text_One_Per_Span (C : in out Context) is
   begin
      With_Pool (C, One_Per_Span_In'Access);
   end Utf8_Text_One_Per_Span;

   procedure Valid_In (C : in out Context; Pool : Byte_Array) is
      Nt    : U32;
      Table : constant Utf8_Rows.Row_Access := Utf8_Rows.Get (C, Nt);
   begin
      for R in 0 .. Last (Nt) loop
         declare
            S : constant Span := Within (Pool, Table (R).Utf8);
         begin
            if not Lw.Encodings.Valid_Utf_8 (Pool, Big (S.First), Big (S.Len)) then
               Fail (C, T_Utf8_Text, U32 (R), "the text is not valid UTF-8");
            end if;
         end;
      end loop;
   end Valid_In;

   procedure Utf8_Text_Valid (C : in out Context) is
   begin
      With_Pool (C, Valid_In'Access);
   end Utf8_Text_Valid;

   Fallback_Keys : constant := 2;

   procedure By_Encoding_In (C : in out Context; Pool : Byte_Array) is
      use type Lw.Utf8.Outcome;
      Ns, Nt : U32;
      Sum    : constant Summaries.Row_Access := Summaries.Get (C, Ns);
      Table  : constant Utf8_Rows.Row_Access := Utf8_Rows.Get (C, Nt);
   begin
      if Ns = 0 then
         return;
      end if;
      for R in 0 .. Last (Nt) loop
         declare
            E      : constant Lw.Encodings.Encoding := Lw.Encodings.Encoding'Val (Sum (0).Text_Encoding);
            Source : constant Span := Within (Pool, Table (R).Source);
            Into   : Byte_Array (0 .. Lw.Utf8.Max_Growth * Big (Source.Len));
            Used   : Length := 0;
            Result : Lw.Utf8.Outcome;
            Want   : constant Span := Within (Pool, Table (R).Utf8);
            Fell   : Boolean;
         begin
            Lw.Utf8.Convert (Code_Page_Words, E, Pool, Source, Into, Used, Result);
            Fell := Result = Lw.Utf8.Fell_Back;
            if Big (Want.Len) /= Used
              or else (for some K in 0 .. Used - 1 => Into (K) /= Pool (Big (Want.First) + K))
            then
               Fail (C, T_Utf8_Text, U32 (R), "the text is not its source read in " & Encoding_Name (E)
                     & (if Fell then ", else Windows-1252" else ""));
            end if;
            Tally (C, U64 (Lw.Encodings.Encoding'Pos (E)) * Fallback_Keys + (if Fell then 1 else 0));
         end;
      end loop;
   end By_Encoding_In;

   procedure Utf8_Text_By_Encoding (C : in out Context) is
   begin
      With_Pool (C, By_Encoding_In'Access);
   end Utf8_Text_By_Encoding;

   Fallback_Names : constant String :=
     "windows_1252,windows_1252 fallback,shift_jis,shift_jis fallback,gbk,gbk fallback,big5,big5 fallback," &
     "euc_kr,euc_kr fallback,utf_8,utf_8 fallback";

   function Tables (List : Table_List) return Table_List_Ref is (new Table_List'(List));

   function Coverage_Laws return Law_List is
     [(Name => S ("coverage_per_section"),
       Statement => S ("coverage has one row per section, in order, and no section has more undecoded bytes than bytes"),
       Needs => Tables ([T_Coverage, T_Section]), Check => Coverage_Per_Section'Access, others => <>),
      (Name => S ("undecoded_by_tag"), Statement => S ("the number of undecoded bytes of each tag equals the pinned table"),
       Needs => Tables ([T_Coverage, T_Section]), Check => Undecoded_By_Tag'Access, Key => Fourcc_Key,
       Pins => S (Pins_Undecoded_By_Tag), others => <>),
      (Name => S ("classed_by_tag"), Statement => S ("the number of classed bytes of each tag equals the pinned table"),
       Needs => Tables ([T_Coverage, T_Section]), Check => Classed_By_Tag'Access, Key => Fourcc_Key,
       Pins => S (Pins_Classed_By_Tag), others => <>),
      (Name => S ("bytes_by_tag"), Statement => S ("the number of inflated body bytes of each tag equals the pinned table"),
       Needs => Tables ([T_Coverage, T_Section]), Check => Bytes_By_Tag'Access, Key => Fourcc_Key,
       Pins => S (Pins_Bytes_By_Tag), others => <>)];

   function Encoding_Laws return Law_List is
     [(Name => S ("utf8_text_one_per_span"),
       Statement => S ("every distinct span of a text field of a stored or derived row that holds a byte of 0x80 or more has exactly one row of utf8_text, the rows ascend by source, and no row's source is ASCII"),
       Needs => Tables ([T_Utf8_Text]), Check => Utf8_Text_One_Per_Span'Access, others => <>),
      (Name => S ("utf8_text_valid"), Statement => S ("every utf8 span of utf8_text is valid UTF-8"),
       Needs => Tables ([T_Utf8_Text]), Check => Utf8_Text_Valid'Access, others => <>),
      (Name => S ("utf8_text_by_encoding"),
       Statement => S ("every row of utf8_text is its source read in the document's code page, else, where the source is not valid in it, in Windows-1252; the number of rows by code page and by whether Windows-1252 was used equals the pinned table"),
       Needs => Tables ([T_Utf8_Text]), Check => Utf8_Text_By_Encoding'Access, Key => Named_Key,
       Key_Enum => S (Fallback_Names),
       Pins => S ("windows_1252=964;shift_jis=508;gbk=2617;gbk fallback=111;big5=23;euc_kr=23;utf_8=63" &
                  ";utf_8 fallback=36"),
       others => <>),
      (Name => S ("text_encoding_uncontested"),
       Statement => S ("where the bytes decide the code page, at most one double-byte code page that reads the most texts finds telling pairs in them"),
       Needs => Tables ([T_Object]), Check => Encoding_Uncontested'Access, others => <>)];

begin
   declare
      Stream : Lw.Text_Calls.Code_Page_Stream;
      Planes : Lw.Text_Calls.Code_Page_Planes;
      State  : U32;
   begin
      Lw.Text_Calls.Code_Pages (Stream, Planes, Code_Page_Words, State);
      if State /= 0 then
         raise Program_Error;
      end if;
   end;
end Text_Laws;
