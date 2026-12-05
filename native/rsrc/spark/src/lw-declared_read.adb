package body Lw.Declared_Read is

   procedure Get_Int (Pool : Bytes; R : in out Reader; C : Coding; Value : out U32) is
      N : constant Big := Width (C);
   begin
      Value := 0;
      if not R.Ok or else Left (R) < N then
         R.Ok := False;
         return;
      end if;
      if Little (C) then
         for I in reverse 0 .. N - 1 loop
            Value := Value * U8_Modulus + U32 (Pool (R.Lo + R.At_Pos + I));
         end loop;
      else
         for I in 0 .. N - 1 loop
            Value := Value * U8_Modulus + U32 (Pool (R.Lo + R.At_Pos + I));
         end loop;
      end if;
      R.At_Pos := R.At_Pos + N;
   end Get_Int;

   procedure Take (R : in out Reader; N : Big; S : out Span) is
   begin
      S := Empty;
      if not R.Ok or else N < 0 or else N > Left (R) then
         R.Ok := False;
         return;
      end if;
      S := (First => U32 (R.Lo + R.At_Pos), Len => U32 (N));
      R.At_Pos := R.At_Pos + N;
   end Take;

   procedure Expect (Pool : Bytes; R : in out Reader; Value : U32; C : Coding) is
      Got : U32;
   begin
      Get_Int (Pool, R, C, Got);
      if Got /= Value then
         R.Ok := False;
      end if;
   end Expect;

   procedure Skip_Zeros (Pool : Bytes; R : in out Reader; N : Big) is
   begin
      if not R.Ok or else N < 0 or else N > Left (R) then
         R.Ok := False;
         return;
      end if;
      for I in 0 .. N - 1 loop
         if Pool (R.Lo + R.At_Pos + I) /= 0 then
            R.Ok := False;
            return;
         end if;
      end loop;
      R.At_Pos := R.At_Pos + N;
   end Skip_Zeros;

   procedure Add
     (Child : Table_Id;
      Elem  : Row_Image;
      Words : in out Word_Table;
      Texts : in out Text_Table;
      Store : in out Bytes;
      Where : in out Lw.Words;
      F     : in out Fill;
      R     : in out Reader)
   is
      Ok : Boolean;
   begin
      case Child is
         when T_Word =>
            if F.Words >= Words'Length then
               R.Ok := False;
               R.Room := False;
               return;
            end if;
            Words (F.Words) := (Value => Get (Elem, Word_At (0)));
            F.Words := F.Words + 1;
         when T_Text =>
            if F.Texts >= Texts'Length then
               R.Ok := False;
               R.Room := False;
               return;
            end if;
            Texts (F.Texts) := (Content => Get_Span (Elem, 0));
            F.Texts := F.Texts + 1;
         when Stored =>
            Append (Store, Where, Child, Elem, Ok);
            if not Ok then
               R.Ok := False;
               R.Room := False;
            end if;
         when others =>
            R.Ok := False;
      end case;
   end Add;

   function Element_Size (E : Element_Kind) return Big is
      List : constant Description := Fields (Of_Element (E));
      Size : Big := 0;
   begin
      for I in 1 .. List.Count loop
         pragma Loop_Invariant (Size in 0 .. Big (I - 1) * 4);
         if List.Items (I).K = Int then
            Size := Size + Width (List.Items (I).C);
         end if;
      end loop;
      return Size;
   end Element_Size;

   procedure Read_Field
     (Fd     : Field;
      Ps     : Place_Desc;
      Pool   : Bytes;
      R      : in out Reader;
      Image  : in out Row_Image;
      Tail   : in out Big)
   with
     Pre  => Valid (Pool, R) and then Tail in -1 .. R.Len,
     Post => Valid (Pool, R) and then R.Lo = R'Old.Lo and then R.Len = R'Old.Len and then R.Room = R'Old.Room
       and then Tail in -1 .. R.Len
   is
      Value : U32;
      S     : Span;
      Count : Big;
      P     : Place := (0, 0);
   begin
      if Fd.K in Int | Fixed_Bytes | Rest | Pascal | Counted | Slack | Again then
         if Fd.Slot >= Ps.Count then
            R.Ok := False;
            return;
         end if;
         P := Ps.Items (Fd.Slot);
         if not Readable (P) and then not (P.Size = Span_Size and then Fits (Max_Row, P.Offset, Span_Size)) then
            R.Ok := False;
            return;
         end if;
      end if;
      case Fd.K is
         when Int =>
            Get_Int (Pool, R, Fd.C, Value);
            if Readable (P) then
               Set (Image, P, Value);
            end if;
         when Again =>
            Get_Int (Pool, R, Fd.C, Value);
            if not Readable (P) or else Value /= Get (Image, P) then
               R.Ok := False;
            end if;
         when Fixed_Bytes | Rest | Pascal | Counted =>
            if Fd.K = Fixed_Bytes then
               Count := Fd.Len;
            elsif Fd.K = Rest then
               Count := Left (R);
               if Fd.Len /= 0 and then (Count = 0 or else Count mod Fd.Len /= 0) then
                  R.Ok := False;
                  return;
               end if;
            else
               Get_Int (Pool, R, (if Fd.K = Pascal then Byte else Be32), Value);
               Count := Big (Value);
            end if;
            Take (R, Count, S);
            if P.Size = Span_Size and then Fits (Max_Row, P.Offset, Span_Size) then
               Set_Span (Image, P.Offset, S);
            else
               R.Ok := False;
            end if;
         when Magic =>
            Expect (Pool, R, Fd.Magic, Be32);
         when Zeros =>
            Skip_Zeros (Pool, R, Fd.Len);
         when Slack =>
            Count := 0;
            while R.Ok and then R.At_Pos < R.Len and then Pool (R.Lo + R.At_Pos) = 0 loop
               pragma Loop_Invariant (Valid (Pool, R) and then Count in 0 .. R.At_Pos);
               pragma Loop_Variant (Increases => R.At_Pos);
               R.At_Pos := R.At_Pos + 1;
               Count := Count + 1;
            end loop;
            if Readable (P) then
               Set (Image, P, U32 (Count));
            end if;
         when Tail_Length =>
            Get_Int (Pool, R, Fd.C, Value);
            if R.Ok and then Big (Value) /= Left (R) then
               R.Ok := False;
            end if;
            Tail := R.At_Pos;
         when Group =>
            R.Ok := False;
      end case;
   end Read_Field;

   procedure Read_Flat
     (L     : Layout;
      T     : Table_Id;
      Pool  : Bytes;
      R     : in out Reader;
      Image : in out Row_Image)
   with
     Pre  => Valid (Pool, R),
     Post => Valid (Pool, R) and then R.Lo = R'Old.Lo and then R.Len = R'Old.Len and then R.Room = R'Old.Room
   is
      List : constant Description := Fields (L);
      Ps   : constant Place_Desc := Places (T);
      Tail : Big := -1;
   begin
      for I in 1 .. List.Count loop
         pragma Loop_Invariant (Valid (Pool, R) and then R.Lo = R'Loop_Entry.Lo and then R.Len = R'Loop_Entry.Len
                                and then R.Room = R'Loop_Entry.Room and then Tail in -1 .. R.Len);
         exit when not R.Ok;
         Read_Field (List.Items (I), Ps, Pool, R, Image, Tail);
      end loop;
   end Read_Flat;

   procedure Read_Group
     (Fd    : Field;
      Ps    : Place_Desc;
      Pool  : Bytes;
      R     : in out Reader;
      Image : in out Row_Image;
      Words : in out Word_Table;
      Texts : in out Text_Table;
      Store : in out Bytes;
      Where : in out Lw.Words;
      F     : in out Fill)
   with
     Pre  => Valid (Pool, R) and then Fits_Out (Words, Texts, Store, Where, F),
     Post => Valid (Pool, R) and then Fits_Out (Words, Texts, Store, Where, F) and then Same_Regions (Where'Old, Where)
       and then R.Lo = R'Old.Lo and then R.Len = R'Old.Len
   is
      First : constant Big := Rows_Of (Fd.Child, Where, F);
      Want  : Big := 0;
      Value : U32;
      Start : Big;
      Elem  : Row_Image;
      Last  : Big;
      Each  : constant Layout := Of_Element (Fd.Of_Each);
      Size  : Big;
   begin
      if Fd.Slot >= Ps.Count or else not Fits (Max_Row, Ps.Items (Fd.Slot).Offset, Span_Size) or else First > U32_Last
      then
         R.Ok := False;
         return;
      end if;
      case Fd.Count is
         when Prefix =>
            Get_Int (Pool, R, Fd.C, Value);
            if Big (Value) > R.Len or else Fd.Per not in 1 .. Pair then
               R.Ok := False;
               return;
            end if;
            Want := Big (Value) * Fd.Per;
         when Fixed =>
            Want := Fd.Len;
         when Fit =>
            Size := Element_Size (Fd.Of_Each);
            if Size = 0 then
               R.Ok := False;
               return;
            end if;
            Want := Left (R) / Size;
         when Until_End =>
            Want := R.Len + 1;
      end case;
      if Want not in 0 .. R.Len + 1 then
         R.Ok := False;
         return;
      end if;
      for K in 0 .. R.Len loop
         pragma Loop_Invariant (Valid (Pool, R) and then Fits_Out (Words, Texts, Store, Where, F)
                                and then Same_Regions (Where'Loop_Entry, Where)
                                and then R.Lo = R'Loop_Entry.Lo and then R.Len = R'Loop_Entry.Len);
         exit when not R.Ok or else K >= Want or else (Fd.Count = Until_End and then R.At_Pos >= R.Len);
         Start := R.At_Pos;
         Elem := Blank;
         Read_Flat (Each, Fd.Child, Pool, R, Elem);
         if R.Ok and then Fd.Stride /= 0 then
            if Start + Fd.Stride < R.At_Pos then
               R.Ok := False;
            else
               Skip_Zeros (Pool, R, Start + Fd.Stride - R.At_Pos);
            end if;
         end if;
         if R.Ok then
            Add (Fd.Child, Elem, Words, Texts, Store, Where, F, R);
         end if;
      end loop;
      Last := Rows_Of (Fd.Child, Where, F);
      if not R.Ok or else Last < First or else Last > U32_Last then
         R.Ok := False;
         return;
      end if;
      if Fd.Count /= Until_End and then Last - First /= Want then
         R.Ok := False;
         return;
      end if;
      Set (Image, Word_At (Ps.Items (Fd.Slot).Offset), U32 (First));
      Set (Image, Word_At (Ps.Items (Fd.Slot).Offset + Word_Size), U32 (Last - First));
   end Read_Group;

   procedure Read
     (L      : Layout;
      T      : Table_Id;
      Pool   : Bytes;
      R      : in out Reader;
      Image  : in out Row_Image;
      Words  : in out Word_Table;
      Texts  : in out Text_Table;
      Store  : in out Bytes;
      Where  : in out Lw.Words;
      F      : in out Fill)
   is
      List : constant Description := Fields (L);
      Ps   : constant Place_Desc := Places (T);
      Tail : Big := -1;
   begin
      for I in 1 .. List.Count loop
         pragma Loop_Invariant (Valid (Pool, R) and then Fits_Out (Words, Texts, Store, Where, F)
                                and then Same_Regions (Where'Loop_Entry, Where)
                                and then R.Lo = R'Loop_Entry.Lo and then R.Len = R'Loop_Entry.Len
                                and then Tail in -1 .. R.Len);
         exit when not R.Ok;
         if List.Items (I).K = Group then
            Read_Group (List.Items (I), Ps, Pool, R, Image, Words, Texts, Store, Where, F);
         else
            Read_Field (List.Items (I), Ps, Pool, R, Image, Tail);
         end if;
      end loop;
   end Read;

end Lw.Declared_Read;
