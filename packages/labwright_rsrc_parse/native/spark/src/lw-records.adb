package body Lw.Records is

   use Lw.Octets;

   U8_Span : constant := 2 ** 8;
   U16_Span : constant := 2 ** 16;
   U24_Span : constant := 2 ** 24;

   function Fixed_Length (Lead : U8) return Offset is
     (if Lead = Lead_Type_Descriptor or else Lead in Lead_Close_First .. Lead_Close_Fixed_Last
      then Pair_Length
      elsif Is_Attribute_Low (Low_Of (Lead))
        and then High_Of (Lead) not in High_Flag_Clear | High_Open | High_Counted
        and then Value_Bytes (High_Of (Lead)) /= None
      then Pair_Length + Value_Bytes (High_Of (Lead))
      else 0)
   with Post => Fixed_Length'Result = 0 or else Fixed_Length'Result in Pair_Length .. Pair_Length + 4;

   function Typed_List_Length (A : Bytes; P : Offset; Hi : Offset) return Offset with
     Pre  => P <= Hi and then Hi <= A'Length,
     Post =>
       Typed_List_Length'Result = 0
       or else
         (Typed_List_Length'Result in List_Tag_At .. Max_Record_Length
          and then Typed_List_Length'Result <= Hi - P
          and then Hi - P >= List_Items_At
          and then
            (if A (P + List_Tag_At) /= Type_Tag_Short
             then Typed_List_Length'Result >= List_Tag_At + List_Item_Length * Offset (A (P + List_Count_At))))
   is
      Count : Offset;
      Tag   : U8;
      Pos   : Offset;
      Step  : Offset;
   begin
      if Hi - P < List_Items_At then
         return 0;
      end if;
      Count := Offset (A (P + List_Count_At));
      Tag := A (P + List_Tag_At);
      if Tag = Type_Tag_Short then
         if List_Items_At + List_Short_Item_Length * Count <= Hi - P then
            return List_Items_At + List_Short_Item_Length * Count;
         end if;
         return 0;
      end if;
      if Tag = Type_Tag_Long or else Tag = Type_Tag_Oid then
         Pos := P + List_Tag_At;
         for I in 1 .. Count loop
            pragma Loop_Invariant (Pos <= Hi);
            pragma Loop_Invariant (Pos - P >= List_Tag_At + List_Item_Length * (I - 1));
            pragma Loop_Invariant (Pos - P <= List_Tag_At + List_Wide_Item_Length * (I - 1));
            Step :=
              (if Hi - Pos > 1 and then A (Pos) = Type_Tag_Oid and then (A (Pos + 1) and Wide_Bit) /= 0
               then List_Wide_Item_Length
               else List_Item_Length);
            if Step > Hi - Pos then
               return 0;
            end if;
            Pos := Pos + Step;
         end loop;
         return Pos - P;
      end if;
      return 0;
   end Typed_List_Length;

   function Record_Length (A : Bytes; P : Offset; Hi : Offset) return Offset is
      Lead  : U8;
      High  : U8;
      Fixed : Offset;
      Size  : Offset;
      Value : Value_Size;
   begin
      if P >= Hi then
         return 0;
      end if;
      Lead := A (P);
      Fixed := Fixed_Length (Lead);
      if Fixed /= 0 then
         return Fixed;
      end if;
      if Lead = Lead_Record then
         if Hi - P < Counted_Header_Length then
            return 0;
         end if;
         Size := Offset (A (P + Length_At));
         if Size /= Offset (Escaped_Length) then
            return Counted_Header_Length + Size;
         end if;
         if Hi - P < Escaped_Header_Length then
            return 0;
         end if;
         return Escaped_Header_Length + Offset (Be16 (A, P + Escaped_Length_At));
      elsif Lead = Lead_Ref then
         if Hi - P < List_Items_At or else A (P + Reference_Item_Count_At) /= Reference_Item_Count then
            return 0;
         end if;
         if A (P + Reference_Tag_At) in Type_Tag_Oid | Type_Tag_Long then
            return Typed_List_Length (A, P, Hi);
         end if;
         return 0;
      elsif Lead = Lead_Marker then
         if Hi - P >= Pair_Length and then A (P + Id_At) = Marker_Tag then
            return Marker_Length;
         end if;
         return 0;
      elsif Lead = Lead_Counted_Wide
        and then Hi - P >= Counted_Header_Length
        and then A (P + Length_At) = Escaped_Length
      then
         if Hi - P < Escaped_Header_Length then
            return 0;
         end if;
         return Escaped_Header_Length + Offset (Be16 (A, P + Escaped_Length_At));
      end if;
      High := High_Of (Lead);
      if Is_Attribute_Low (Low_Of (Lead)) and then High /= High_Flag_Clear then
         if High = High_Counted then
            if Hi - P >= Counted_Header_Length then
               return Counted_Header_Length + Offset (A (P + Length_At));
            end if;
            return 0;
         end if;
         Value := Value_Bytes (High);
         if Value /= None then
            return Pair_Length + Value;
         end if;
      end if;
      if High = High_Flag_Clear or else High = High_Open then
         if Hi - P >= List_Items_At and then Is_Type_Tag (A (P + List_Tag_At)) then
            return Typed_List_Length (A, P, Hi);
         end if;
         return Pair_Length;
      end if;
      return 0;
   end Record_Length;

   function Header_Length (A : Bytes; P : Offset; Hi : Offset) return Offset is
   begin
      if Hi - P < Header_Length_Narrow
        or else A (P + Header_Item_Count_At) /= Header_Item_Count
        or else A (P + Header_Kind_Tag_At) /= Type_Tag_Long
        or else A (P + Header_Oid_Tag_At) /= Type_Tag_Oid
      then
         return 0;
      end if;
      if (A (P + Header_Oid_At) and Wide_Bit) /= 0 and then Hi - P >= Header_Length_Wide then
         return Header_Length_Wide;
      end if;
      return Header_Length_Narrow;
   end Header_Length;

   function Is_Rect_Raw (Raw : U16) return Boolean is
     (Raw in Raw_Term_Bounds | Raw_Total_Bounds | Raw_Src_Rect | Raw_Saved_Size);

   function Is_Float_Raw (Raw : U16) return Boolean is
     (Raw in Raw_Scale_First .. Raw_Scale_Last | Raw_Std_Num_Min .. Raw_Std_Num_Inc);

   function Blob (Raw : U16; Text_At : Offset; Text_Length : Offset; Flat_At : Offset; Flat_Length : Offset) return Attr
   is ((No_Attr
        with delta
          Found       => True,
          Raw         => Raw,
          Has_Text    => True,
          Text_At     => Text_At,
          Text_Length => Text_Length,
          Has_Flat    => True,
          Flat_At     => Flat_At,
          Flat_Length => Flat_Length));

   function Scalar (Raw : U16; Kind : Scalar_Width; Value : U32; Flat_At : Offset) return Attr is
     ((No_Attr
       with delta
         Found       => True,
         Raw         => Raw,
         Kind        => Kind,
         Has_Int     => True,
         Int         => Value,
         Has_Flat    => Scalar_Bytes (Kind) /= 0,
         Flat_At     => Flat_At,
         Flat_Length => Scalar_Bytes (Kind)));

   function Decode (A : Bytes; P : Offset; Hi : Offset) return Attr is
      Lead      : U8;
      High      : U8;
      Raw       : U16;
      Counted   : Boolean;
      Size      : Offset;
      Header    : Offset;
      Start     : Offset;
      From      : Offset;
      To        : Offset;
      Finish    : Offset;
      Length    : Offset;
      Printable : Offset;
      Value     : Value_Size;
   begin
      if Hi - P < Pair_Length then
         return No_Attr;
      end if;
      Lead := A (P);
      Raw := Raw_Id (Lead, A (P + Id_At));
      Counted := Lead = Lead_Counted or else Lead = Lead_Counted_Wide;

      if Lead = Lead_Counted_Wide
        and then Hi - P >= Counted_Header_Length
        and then Raw = Raw_Prop_Item_Name
        and then A (P + Length_At) /= Escaped_Length
      then
         Size := Offset (A (P + Length_At));
         if Size <= Hi - P - Counted_Header_Length then
            return Blob (Raw, P + Counted_Header_Length, Size, P + Counted_Header_Length, Size);
         end if;
      end if;

      if Counted
        and then Hi - P >= Counted_Header_Length + Rect_Payload_Length
        and then A (P + Length_At) = Rect_Payload_Length
      then
         Start := P + Counted_Header_Length;
         if Is_Rect_Raw (Raw) then
            return
              (No_Attr
               with delta
                 Found  => True,
                 Raw    => Raw,
                 Kind   => Width_Rect,
                 Top    => To_I16 (Be16 (A, Start)),
                 Left   => To_I16 (Be16 (A, Start + Be16_Size)),
                 Bottom => To_I16 (Be16 (A, Start + 2 * Be16_Size)),
                 Right  => To_I16 (Be16 (A, Start + 3 * Be16_Size)));
         end if;
         if Is_Float_Raw (Raw) then
            return
              (No_Attr
               with delta
                 Found       => True,
                 Raw         => Raw,
                 Kind        => Width_F64,
                 Float_Bits  => Be64 (A, Start),
                 Has_Flat    => True,
                 Flat_At     => Start,
                 Flat_Length => Rect_Payload_Length);
         end if;
      end if;

      if Lead = Lead_Counted_Wide
        and then Hi - P >= Escaped_Header_Length
        and then A (P + Length_At) = Escaped_Length
      then
         Size := Offset (Be16 (A, P + Escaped_Length_At));
         if Size <= Hi - P - Escaped_Header_Length and then Size >= Text_Length_Size then
            Length := Word (A, P + Escaped_Header_Length);
            From := P + Escaped_Header_Length + Text_Length_Size;
            Finish := P + Escaped_Header_Length + Size;
            To := (if Length <= Finish - From then From + Length else Finish);
            Printable := Count_Printable (A, From, To - From);
            if To /= From and then Printable * Printable_Share_Denominator >= (To - From) * Printable_Share_Numerator
            then
               return Blob (Raw, From, To - From, P + Escaped_Header_Length, Size);
            end if;
         end if;
      end if;

      if Lead = Lead_Counted_Wide and then Hi - P >= Counted_Header_Length and then Raw = Raw_Const_Value then
         Size := Offset (A (P + Length_At));
         if Size /= Offset (Escaped_Length)
           and then Size /= Rect_Payload_Length
           and then Size >= Min_Constant_Text_Payload
           and then Size <= Hi - P - Counted_Header_Length
         then
            Start := P + Counted_Header_Length;
            Length := Word (A, Start);
            if Length >= 1
              and then Length <= Size - Text_Length_Size
              and then
                not (Length <= Max_Scalar_Text_Length and then Size - Text_Length_Size - Length >= Min_Scalar_Slack)
              and then All_Printable (A, Start + Text_Length_Size, Length)
            then
               return Blob (Raw, Start + Text_Length_Size, Length, Start, Size);
            end if;
         end if;
      end if;

      if Counted then
         if Hi - P < Counted_Header_Length then
            return No_Attr;
         end if;
         Header := Counted_Header_Length;
         Size := Offset (A (P + Length_At));
         if Lead = Lead_Counted_Wide and then Size = Offset (Escaped_Length) then
            if Hi - P < Escaped_Header_Length then
               return No_Attr;
            end if;
            Header := Escaped_Header_Length;
            Size := Offset (Be16 (A, P + Escaped_Length_At));
         end if;
         if Size > Hi - P - Header then
            return No_Attr;
         end if;
         return
           (No_Attr
            with delta
              Found       => True,
              Raw         => Raw,
              Kind        => Width_Container,
              Has_Int     => True,
              Int         => (if Size > 0 then U32 (A (P + Header)) else 0),
              Has_Flat    => True,
              Flat_At     => P + Header,
              Flat_Length => Size);
      end if;

      High := High_Of (Lead);
      if not Is_Attribute_Low (Low_Of (Lead)) then
         return No_Attr;
      end if;
      Value := Value_Bytes (High);
      if Value = None then
         return No_Attr;
      end if;
      if High = High_Flag_Clear
        and then Lead /= Lead_Type_Descriptor
        and then Hi - P >= List_Items_At
        and then Is_Type_Tag (A (P + List_Tag_At))
      then
         return No_Attr;
      end if;
      Start := P + Pair_Length;
      if Value > Hi - Start then
         return No_Attr;
      end if;
      case High is
         when High_Flag_Clear =>
            return Scalar (Raw, Width_Flag, 0, Start);

         when High_U8 =>
            return Scalar (Raw, Width_U8, U32 (A (Start)), Start);

         when High_U16 =>
            return Scalar (Raw, Width_U16, U32 (Be16 (A, Start)), Start);

         when High_U24 =>
            return
              Scalar
                (Raw, Width_U24, Shift_Left (U32 (Be16 (A, Start)), U8_Bits) or U32 (A (Start + Be16_Size)), Start);

         when High_U32 =>
            return Scalar (Raw, Width_Rgb, Be32 (A, Start), Start);

         when others =>
            return Scalar (Raw, Width_Flag, 1, Start);
      end case;
   end Decode;

   function Sign_Extended (Value : U32; Span : I64) return I32 is
     (if I64 (Value mod U32 (Span)) >= Span / 2
      then I32 (I64 (Value mod U32 (Span)) - Span)
      else I32 (Value mod U32 (Span)))
   with Pre => Span in U8_Span | U16_Span | U24_Span;

   function Signed (Kind : Width; Value : U32) return I32 is
     (case Kind is
        when Width_U8 => Sign_Extended (Value, U8_Span),
        when Width_U16 => Sign_Extended (Value, U16_Span),
        when Width_U24 => Sign_Extended (Value, U24_Span),
        when others => To_I32 (Value));

end Lw.Records;
