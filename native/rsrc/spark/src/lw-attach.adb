with Lw.Graph_Ids;         use Lw.Graph_Ids;
with Lw.Primitive_Offsets; use Lw.Primitive_Offsets;

package body Lw.Attach is

   Unknown_Offset : constant := Lw.Primitive_Offsets.Unknown;

   Shift_Register_Offset : constant := 4;
   Strip_Width : constant := 8;
   Strip_Target_Offset : constant := 8;

   procedure Claim (Index : in out U32_Array; At_Row : Big; Owner : U32) with
     Pre => Index'First = 0 and then At_Row in 0 .. Index'Length - 1
   is
      Prev : constant U32 := Index (At_Row);
   begin
      if Prev = Ambiguous then
         return;
      end if;
      if Prev = None then
         Index (At_Row) := Owner;
      elsif Prev /= Owner then
         Index (At_Row) := Ambiguous;
      end if;
   end Claim;

   function Is_Endpoint_Class (Code : U16) return Boolean is
     (Of_Class (Code, Terminal_Holder) or else Of_Class (Code, Panel_Terminal));

   procedure Claim_Children
     (Objects     : Object_Row_Array;
      Facts       : Facts_Array;
      Ref_Rows    : U32_Array;
      References  : Reference_Row_Array;
      Key         : U64_Array;
      Order       : U32_Array;
      T           : Big;
      Terminal_Of : in out U32_Array;
      Dco_Of      : in out U32_Array)
   with
     Pre => Ref_Rows'First = 0 and then Key'First = 0 and then Order'First = 0 and then Linked (Objects, Facts, Ref_Rows, References, Key, Order) and then Has_Row (Objects, T)
       and then Terminal_Of'First = 0 and then Terminal_Of'Length = Objects'Length and then Dco_Of'First = 0
       and then Dco_Of'Length = Objects'Length
   is
      Stop   : constant Big := Big'Min (Big (Facts (T).Ref_End), Ref_Rows'Length);
      K      : Big;
      Target : Maybe_Row;
   begin
      for P in Big (Facts (T).Ref_First) .. Stop - 1 loop
         K := Big (Ref_Rows (P));
         if K < References'Length and then References (K).Kind = Ref_Value (Child_Ref) then
            Target := Find_Near (Objects, Facts, Key, Order, T, References (K).Target_Oid);
            if Target /= No_Row then
               Claim (Terminal_Of, Target, U32 (T));
               if Is_Endpoint_Class (Objects (Target).Class_Code)
                 and then Has_Ref (Facts, Ref_Rows, References, Target, Ref_Value (Dco_Ref), Objects (T).Oid)
               then
                  Claim (Dco_Of, T, U32 (Target));
               end if;
            end if;
         end if;
      end loop;
   end Claim_Children;

   procedure Build
     (Objects     : Object_Row_Array;
      Facts       : Facts_Array;
      Ref_Rows    : U32_Array;
      References  : Reference_Row_Array;
      Key         : U64_Array;
      Order       : U32_Array;
      Terminal_Of : out U32_Array;
      Dco_Of      : out U32_Array)
   is
   begin
      Terminal_Of := [others => None];
      Dco_Of := [others => None];
      for T in Objects'Range loop
         if In_Diagram (Objects, T) and then Facts (T).Term_Bounds.Known then
            Claim_Children (Objects, Facts, Ref_Rows, References, Key, Order, T, Terminal_Of, Dco_Of);
         end if;
      end loop;
   end Build;

   function Bounds (Objects : Object_Row_Array; R : Maybe_Row) return Maybe_Rect is
     (if R = No_Row or else Objects (R).Has_Bounds = 0 then No_Rect
      else (Known => True, Box => (Left => Objects (R).Left, Top => Objects (R).Top, Right => Objects (R).Right,
                                   Bottom => Objects (R).Bottom)));

   function Bounded_Owner (Objects : Object_Row_Array; R : Maybe_Row) return Maybe_Row is
      At_Row : Maybe_Row := R;
   begin
      while At_Row /= No_Row loop
         pragma Loop_Invariant (At_Row in 0 .. Objects'Length - 1);
         pragma Loop_Variant (Decreases => At_Row);
         if Objects (At_Row).Has_Bounds /= 0 then
            return At_Row;
         end if;
         At_Row := Parent_Of (Objects, At_Row);
      end loop;
      return No_Row;
   end Bounded_Owner;

   function Owner_Bounds (Objects : Object_Row_Array; R : Maybe_Row) return Maybe_Rect is
     (if R = No_Row then No_Rect else Bounds (Objects, Bounded_Owner (Objects, R)));

   function Shown_Label (Pool : Byte_Array; Objects : Object_Row_Array; R : Big) return Maybe_Row with
     Pre  => Has_Row (Objects, R) and then Pool'First = 0,
     Post => Shown_Label'Result < Objects'Length
   is
      Stop : constant Big := Child_End (Objects, R);
      C    : Big := R + 1;
   begin
      while C < Stop loop
         pragma Loop_Invariant (C > R and then C < Objects'Length);
         pragma Loop_Variant (Increases => C);
         if Of_Class (Class_Of (Objects, C), Text_Label)
           and then (Trimmed_Label (Pool, Objects, C).Len /= 0 or else Objects (C).Short_Text /= 0)
         then
            return (if Has (Objects (C).Flags, Label_Hidden) then No_Row else C);
         end if;
         C := Child_End (Objects, C);
      end loop;
      return No_Row;
   end Shown_Label;

   function Inside (L : Rect; B : Rect) return Boolean is
     (L.Left >= B.Left and then L.Top >= B.Top and then L.Right <= B.Right and then L.Bottom <= B.Bottom);

   function Union (A : Rect; B : Rect) return Rect is
     ((Left => I32'Min (A.Left, B.Left), Top => I32'Min (A.Top, B.Top), Right => I32'Max (A.Right, B.Right),
       Bottom => I32'Max (A.Bottom, B.Bottom)));

   function Body_Of (Pool : Byte_Array; Objects : Object_Row_Array; R : Big) return Maybe_Rect is
      B     : constant Maybe_Rect := Bounds (Objects, R);
      Label : Maybe_Row;
      L     : Maybe_Rect;
      U     : Maybe_Rect := No_Rect;
      Frame : Maybe_Rect := No_Rect;
      V     : Maybe_Rect;
      Kb    : Maybe_Rect;
      Clip  : Rect;
      Stop  : constant Big := Child_End (Objects, R);
      C     : Big := R + 1;
   begin
      if not B.Known then
         return B;
      end if;
      Label := Shown_Label (Pool, Objects, R);
      if Label = No_Row then
         return B;
      end if;
      L := Bounds (Objects, Label);
      if not L.Known or else not Inside (L.Box, B.Box) then
         return B;
      end if;
      while C < Stop loop
         pragma Loop_Invariant (C > R and then C < Objects'Length);
         pragma Loop_Variant (Increases => C);
         Kb := Bounds (Objects, C);
         if C /= Label and then Kb.Known and then Positive_Box (Kb.Box) then
            if U.Known then
               U.Box := Union (U.Box, Kb.Box);
            else
               U := Kb;
            end if;
            if Role_Of (Objects, C) = Code (Decoration_Role) and then Kb.Box.Right = B.Box.Right
              and then Kb.Box.Bottom = B.Box.Bottom
              and then (not Frame.Known or else Area (Kb.Box) > Area (Frame.Box))
            then
               Frame := Kb;
            end if;
         end if;
         C := Child_End (Objects, C);
      end loop;
      V := (if Role_Of (Objects, R) /= Code (Structure_Role) and then Frame.Known then Frame else U);
      if not V.Known then
         return B;
      end if;
      Clip := (Left => I32'Max (V.Box.Left, B.Box.Left), Top => I32'Max (V.Box.Top, B.Box.Top),
               Right => I32'Min (V.Box.Right, B.Box.Right), Bottom => I32'Min (V.Box.Bottom, B.Box.Bottom));
      return (if Positive_Box (Clip) then (Known => True, Box => Clip) else B);
   end Body_Of;

   function Endpoint_Terminal (Objects : Object_Row_Array; Terminal_Of : U32_Array; E : Maybe_Row) return Maybe_Row
   is
      T : U32;
   begin
      if E = No_Row or else not Is_Endpoint_Class (Objects (E).Class_Code) then
         return No_Row;
      end if;
      T := Terminal_Of (E);
      if T = Ambiguous or else T = None or else Big (T) >= Objects'Length then
         return No_Row;
      end if;
      return Big (T);
   end Endpoint_Terminal;

   function Endpoint_Constant (Objects : Object_Row_Array; E : Maybe_Row) return Maybe_Row is
      Stop : Big;
      C    : Big;
   begin
      if E = No_Row or else not Of_Class (Objects (E).Class_Code, Terminal_Holder) then
         return No_Row;
      end if;
      Stop := Child_End (Objects, E);
      C := E + 1;
      while C < Stop loop
         pragma Loop_Invariant (C > E and then C < Objects'Length);
         pragma Loop_Variant (Increases => C);
         if Of_Class (Class_Of (Objects, C), Constant_Node) then
            return C;
         end if;
         C := Child_End (Objects, C);
      end loop;
      return No_Row;
   end Endpoint_Constant;

   function Constant_Bounds
     (Pool : Byte_Array; Objects : Object_Row_Array; Predates : Boolean; E : Maybe_Row) return Maybe_Rect
   is
      K    : Maybe_Row;
      Stop : Big;
      C    : Big;
   begin
      if Predates then
         return No_Rect;
      end if;
      K := Endpoint_Constant (Objects, E);
      if K = No_Row then
         return No_Rect;
      end if;
      Stop := Child_End (Objects, K);
      C := K + 1;
      while C < Stop loop
         pragma Loop_Invariant (C > K and then C < Objects'Length);
         pragma Loop_Variant (Increases => C);
         if Objects (C).Has_Bounds /= 0 then
            return Body_Of (Pool, Objects, C);
         end if;
         C := Child_End (Objects, C);
      end loop;
      return No_Rect;
   end Constant_Bounds;

   function Element_Of (Objects : Object_Row_Array; Ch : Big) return Maybe_Rect with
     Pre => Has_Row (Objects, Ch)
   is
      Stop    : constant Big := Child_End (Objects, Ch);
      C       : Big := Ch + 1;
      Element : Maybe_Rect := No_Rect;
      Kb      : Maybe_Rect;
   begin
      while C < Stop loop
         pragma Loop_Invariant (C > Ch and then C < Objects'Length);
         pragma Loop_Variant (Increases => C);
         Kb := Bounds (Objects, C);
         if Kb.Known and then not Of_Class (Class_Of (Objects, C), Chrome_Part)
           and then not Of_Class (Class_Of (Objects, C), Text_Label)
           and then (not Element.Known or else Kb.Box.Left > Element.Box.Left)
         then
            Element := Kb;
         end if;
         C := Child_End (Objects, C);
      end loop;
      return Element;
   end Element_Of;

   function Constant_Element_Bounds (Objects : Object_Row_Array; Predates : Boolean; E : Maybe_Row) return Maybe_Rect
   is
      K    : Maybe_Row;
      Stop : Big;
      C    : Big;
   begin
      if Predates then
         return No_Rect;
      end if;
      K := Endpoint_Constant (Objects, E);
      if K = No_Row then
         return No_Rect;
      end if;
      Stop := Child_End (Objects, K);
      C := K + 1;
      while C < Stop loop
         pragma Loop_Invariant (C > K and then C < Objects'Length);
         pragma Loop_Variant (Increases => C);
         if Objects (C).Has_Bounds /= 0 then
            if not Of_Class (Class_Of (Objects, C), Array_Control) then
               return No_Rect;
            end if;
            return Element_Of (Objects, C);
         end if;
         C := Child_End (Objects, C);
      end loop;
      return No_Rect;
   end Constant_Element_Bounds;

   function Terminal_Bounds
     (Objects : Object_Row_Array; Facts : Facts_Array; Terminal_Of : U32_Array; Predates : Boolean;
      E       : Maybe_Row) return Maybe_Rect
   is
      T     : Maybe_Row;
      Frame : Maybe_Rect;
   begin
      if Predates then
         return No_Rect;
      end if;
      T := Endpoint_Terminal (Objects, Terminal_Of, E);
      if T = No_Row or else not Facts (T).Term_Bounds.Known then
         return No_Rect;
      end if;
      Frame := Owner_Bounds (Objects, Parent_Of (Objects, T));
      if not Frame.Known then
         return No_Rect;
      end if;
      return (Known => True, Box => Shift (Facts (T).Term_Bounds.Box, Frame.Box.Top, Frame.Box.Left));
   end Terminal_Bounds;

   function Dco_Child_Of
     (Objects : Object_Row_Array; Facts : Facts_Array; Predates : Boolean; E : Maybe_Row) return Dco_Child
   is
      None_Child : constant Dco_Child := (Known => False, Centre => (0, 0), Wide_Row => False, Box => (0, 0, 0, 0));
      Part  : Maybe_Row := No_Row;
      Stop  : Big;
      C     : Big;
      Rel   : Rect;
      Frame : Maybe_Rect;
      W, H  : I32;
   begin
      if Predates or else E = No_Row or else not Of_Class (Objects (E).Class_Code, Terminal_Holder)
        or else Objects (E).Has_Bounds /= 0
      then
         return None_Child;
      end if;
      Stop := Child_End (Objects, E);
      C := E + 1;
      while C < Stop loop
         pragma Loop_Invariant (C > E and then C < Objects'Length and then Part < C);
         pragma Loop_Variant (Increases => C);
         if Facts (C).Term_Bounds.Known then
            if Part /= No_Row then
               return None_Child;
            end if;
            Part := C;
         end if;
         C := Child_End (Objects, C);
      end loop;
      if Part = No_Row then
         return None_Child;
      end if;
      Rel := Facts (Part).Term_Bounds.Box;
      Frame := Owner_Bounds (Objects, E);
      if not Frame.Known then
         return None_Child;
      end if;
      W := Sub (Rel.Right, Rel.Left);
      H := Sub (Rel.Bottom, Rel.Top);
      return (Known    => True,
              Centre   => (X => Add (Add (Frame.Box.Left, Rel.Left), Half (W)),
                           Y => Add (Add (Frame.Box.Top, Rel.Top), Half (H))),
              Wide_Row => Of_Class (Objects (Part).Class_Code, By_Name_Terminal) and then W > H,
              Box      => Shift (Rel, Frame.Box.Top, Frame.Box.Left));
   end Dco_Child_Of;

   function Attach_Rect
     (Pool : Byte_Array; Objects : Object_Row_Array; Facts : Facts_Array; Terminal_Of : U32_Array;
      Predates : Boolean; E : Maybe_Row) return Maybe_Rect
   is
      T : constant Maybe_Rect := Terminal_Bounds (Objects, Facts, Terminal_Of, Predates, E);
   begin
      if T.Known then
         return T;
      end if;
      return Constant_Bounds (Pool, Objects, Predates, E);
   end Attach_Rect;

   function Point_From
     (Objects : Object_Row_Array; Terminal_Of : U32_Array; Predates : Boolean;
      Rect_Of : Maybe_Rect; E : Maybe_Row) return Maybe_Point
   is
      R  : Maybe_Rect := Rect_Of;
      Px : I32;
      T  : Maybe_Row;
   begin
      if not R.Known then
         if Predates or else E = No_Row or else not Of_Class (Objects (E).Class_Code, Panel_Terminal) then
            return No_Point;
         end if;
         R := Bounds (Objects, E);
         if not R.Known then
            return No_Point;
         end if;
      end if;
      Px := Add (R.Box.Left, Half (Sub (R.Box.Right, R.Box.Left)));
      if Rect_Of.Known then
         T := Endpoint_Terminal (Objects, Terminal_Of, E);
         if T /= No_Row then
            if Of_Class (Objects (T).Class_Code, Right_Shift_Register) then
               Px := Sub (Px, Shift_Register_Offset);
            elsif Of_Class (Objects (T).Class_Code, Left_Shift_Register) then
               Px := Add (Px, Shift_Register_Offset);
            end if;
         end if;
      end if;
      return (Known => True, P => (X => Px, Y => Add (R.Box.Top, Half (Sub (R.Box.Bottom, R.Box.Top)))));
   end Point_From;

   function Strip_Target
     (Objects : Object_Row_Array; Terminal_Of : U32_Array; E : Maybe_Row;
      Rect_Of : Maybe_Rect; At_Point : Maybe_Point) return Maybe_Point
   is
      T : Maybe_Row;
   begin
      if not Rect_Of.Known or else not At_Point.Known or else Width (Rect_Of.Box) /= Strip_Width then
         return No_Point;
      end if;
      T := Endpoint_Terminal (Objects, Terminal_Of, E);
      if T = No_Row or else not (Of_Class (Objects (T).Class_Code, By_Name_Terminal)
                                 or else Of_Class (Objects (T).Class_Code, Bundle_Terminal))
      then
         return No_Point;
      end if;
      return (Known => True, P => (X => Sub (At_Point.P.X, Strip_Target_Offset), Y => At_Point.P.Y));
   end Strip_Target;

   function Anchor
     (Pool : Byte_Array; Objects : Object_Row_Array; Predates : Boolean; E : Maybe_Row) return Maybe_Rect
   is
      B : constant Maybe_Rect := Constant_Bounds (Pool, Objects, Predates, E);
   begin
      if B.Known then
         return B;
      end if;
      return Owner_Bounds (Objects, E);
   end Anchor;

   function Exact_Attach
     (Pool : Byte_Array; Objects : Object_Row_Array; Terminal_Of : U32_Array;
      Predates : Boolean; E : Maybe_Row) return Boolean
   is
      T     : constant Maybe_Row := Endpoint_Terminal (Objects, Terminal_Of, E);
      P     : Maybe_Row;
      Frame : Maybe_Row;
   begin
      if T = No_Row then
         return not Constant_Bounds (Pool, Objects, Predates, E).Known;
      end if;
      P := Parent_Of (Objects, T);
      if P = No_Row then
         return False;
      end if;
      Frame := Bounded_Owner (Objects, P);
      return Frame /= No_Row and then Objects (Frame).Role = Code (Structure_Role);
   end Exact_Attach;

   function Single_Op (Code : U16) return Boolean is
     (Of_Class (Code, Build_Array) or else Of_Class (Code, Bundle) or else Of_Class (Code, Concatenate_Strings)
      or else Of_Class (Code, Index_Array) or else Of_Class (Code, Compound_Arithmetic)
      or else Of_Class (Code, Format_Into_String) or else Of_Class (Code, Merge_Errors)
      or else Of_Class (Code, Replace_Array_Subset));

   function Primitive_Terminal (Objects : Object_Row_Array; Facts : Facts_Array; E : Maybe_Row) return Partial is
      None_Partial : constant Partial := (Known => False, Has_X => False, Has_Y => False, X => 0, Y => 0);
      P      : Maybe_Row;
      Box    : Maybe_Rect;
      Key    : Big;
      Number : Big := 0;
      Found  : Boolean := False;
      Stop   : Big;
      C      : Big;
      Hit    : Offset_Hit;
   begin
      if E = No_Row or else not Of_Class (Objects (E).Class_Code, Terminal_Holder) then
         return None_Partial;
      end if;
      P := Parent_Of (Objects, E);
      if P = No_Row then
         return None_Partial;
      end if;
      Box := Bounds (Objects, P);
      if not Box.Known then
         return None_Partial;
      end if;
      if Facts (P).Prim_Res.Known then
         Key := Big (Facts (P).Prim_Res.Value);
      elsif Single_Op (Objects (P).Class_Code) then
         Key := -Big (Objects (P).Class_Code);
      else
         return None_Partial;
      end if;
      Stop := Child_End (Objects, P);
      C := P + 1;
      while C < Stop loop
         pragma Loop_Invariant (C > P and then C < Objects'Length and then Number in 0 .. C - P - 1);
         pragma Loop_Variant (Increases => C);
         if Of_Class (Class_Of (Objects, C), Terminal_Holder) then
            if C = E then
               Found := True;
               exit;
            end if;
            Number := Number + 1;
         end if;
         C := Child_End (Objects, C);
      end loop;
      if not Found then
         return None_Partial;
      end if;
      Hit := Offset_Of (Key, Number, Big (Width (Box.Box)), Big (Height (Box.Box)));
      if not Hit.Found then
         return None_Partial;
      end if;
      return (Known => True, Has_X => Hit.Dx /= Unknown_Offset, Has_Y => Hit.Dy /= Unknown_Offset,
              X => (if Hit.Dx /= Unknown_Offset then Add (Box.Box.Left, I32 (Hit.Dx)) else 0),
              Y => (if Hit.Dy /= Unknown_Offset then Add (Box.Box.Top, I32 (Hit.Dy)) else 0));
   end Primitive_Terminal;

   function Primitive_Attach (Objects : Object_Row_Array; Facts : Facts_Array; E : Maybe_Row) return Maybe_Point is
      T : constant Partial := Primitive_Terminal (Objects, Facts, E);
   begin
      if not T.Known or else not T.Has_X or else not T.Has_Y then
         return No_Point;
      end if;
      return (Known => True, P => (X => T.X, Y => T.Y));
   end Primitive_Attach;

end Lw.Attach;
